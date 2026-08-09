# Databricks notebook source
# MAGIC %md
# MAGIC # MeridianPay — Build the Lakehouse
# MAGIC Synthetic cross-border payments data -> Bronze -> Silver -> Gold,
# MAGIC plus Unity Catalog governance and an MLflow-tracked fraud model.

# COMMAND ----------
# Terraform injects these as spark.meridianpay.* cluster conf. The defaults keep
# the notebook runnable on its own (Free Edition, or an ad-hoc cluster).
def conf(key, default):
    try:
        value = spark.conf.get(f"spark.meridianpay.{key}")
    except Exception:
        return default
    return value or default


CATALOG = conf("catalog", "meridianpay")
ANALYST_GROUP = conf("analyst_group", "fraud-analysts")
corridors = [c.strip() for c in conf("corridors", "US->MX,US->EU,US->BR,US->IN,US->PH").split(",") if c.strip()]
unrestricted = [c.strip() for c in conf("unrestricted_corridors", "US->MX").split(",") if c.strip()]

spark.sql(f"USE CATALOG {CATALOG}")

# COMMAND ----------
# MAGIC %md ## 1. Synthetic transactions
import random, uuid
from datetime import datetime, timedelta
from pyspark.sql import functions as F

# Destination country code -> settlement currency. Corridors whose destination
# is not listed settle in USD.
CURRENCY_BY_COUNTRY = {
    "MX": "MXN", "EU": "EUR", "BR": "BRL", "IN": "INR", "PH": "PHP",
    "GB": "GBP", "NG": "NGN", "KE": "KES", "CO": "COP", "VN": "VND",
}


def destination(corridor):
    return corridor.split("->")[-1].strip()


currencies = {c: CURRENCY_BY_COUNTRY.get(destination(c), "USD") for c in corridors}

def gen_rows(n):
    base = datetime(2026, 1, 1)
    for _ in range(n):
        c = random.choice(corridors)
        yield (
            str(uuid.uuid4()),
            f"sender_{random.randint(1, 5000)}",
            f"receiver_{random.randint(1, 8000)}",
            round(random.expovariate(1/250.0), 2),
            currencies[c],
            c,
            (base + timedelta(seconds=random.randint(0, 60*60*24*30))).isoformat(),
            f"device_{random.randint(1, 3000)}",
            1 if random.random() < 0.01 else 0,
        )

cols = ["txn_id","sender","receiver","amount","currency","corridor","event_ts","device_id","is_fraud"]
raw_df = spark.createDataFrame(list(gen_rows(1_000_000)), cols)

# Land as JSON so the DLT pipeline can pick it up via Auto Loader.
raw_df.write.mode("overwrite").json(f"/Volumes/{CATALOG}/bronze/landing/transactions")

# COMMAND ----------
# MAGIC %md ## 2. Bronze (direct write for the interactive path)
raw_df.write.mode("overwrite").saveAsTable(f"{CATALOG}.bronze.transactions_raw")

# COMMAND ----------
# MAGIC %md ## 3. Customer dimension
dest_countries = sorted({destination(c) for c in corridors})
cust = spark.range(1, 8001).select(
    F.concat(F.lit("receiver_"), F.col("id")).alias("receiver"),
    (F.rand() * 3).cast("int").alias("risk_band"),
    F.element_at(F.array(*[F.lit(x) for x in dest_countries]),
                 (F.rand() * len(dest_countries) + 1).cast("int")).alias("dest_country"),
)
cust.write.mode("overwrite").saveAsTable(f"{CATALOG}.silver.customers")

# COMMAND ----------
# MAGIC %md ## 4. Silver: cleanse + conform + join
silver = (
    spark.table(f"{CATALOG}.bronze.transactions_raw")
    .dropDuplicates(["txn_id"])
    .filter("amount > 0")
    .join(spark.table(f"{CATALOG}.silver.customers"), "receiver", "left")
    .withColumn("event_ts", F.to_timestamp("event_ts"))
)
silver.write.mode("overwrite").saveAsTable(f"{CATALOG}.silver.transactions")

# COMMAND ----------
# MAGIC %md ## 5. Gold: fraud aggregates + velocity features
from pyspark.sql import Window
w = Window.partitionBy("sender").orderBy(F.col("event_ts").cast("long")).rangeBetween(-3600, 0)

gold = (
    spark.table(f"{CATALOG}.silver.transactions")
    .withColumn("txns_last_hr", F.count("*").over(w))
    .withColumn("amt_last_hr", F.sum("amount").over(w))
)
gold.write.mode("overwrite").saveAsTable(f"{CATALOG}.gold.transaction_features")

(spark.table(f"{CATALOG}.gold.transaction_features")
    .groupBy("corridor", F.date_trunc("hour", "event_ts").alias("hr"))
    .agg(F.avg("is_fraud").alias("fraud_rate"), F.count("*").alias("txn_count"))
    .write.mode("overwrite").saveAsTable(f"{CATALOG}.gold.fraud_by_corridor"))

# COMMAND ----------
# MAGIC %md ## 6. Governance — row filter + column mask (the FSI talking point)
# Members of the analyst group see every corridor; everyone else is scoped to
# the unrestricted list. Note the filter has to name a corridor subset to
# actually restrict anything — a predicate like `corridor LIKE 'US->%'` matches
# every row this generator produces and would silently be a no-op.
def sql_str(value):
    return "'" + value.replace("'", "''") + "'"


scope = ", ".join(sql_str(c) for c in unrestricted)
scope_predicate = f"corridor IN ({scope})" if unrestricted else "FALSE"

spark.sql(f"""
CREATE OR REPLACE FUNCTION {CATALOG}.gold.corridor_filter(corridor STRING)
RETURN is_account_group_member({sql_str(ANALYST_GROUP)}) OR {scope_predicate}
""")
spark.sql(f"""
ALTER TABLE {CATALOG}.gold.transaction_features
SET ROW FILTER {CATALOG}.gold.corridor_filter ON (corridor)
""")
spark.sql(f"""
CREATE OR REPLACE FUNCTION {CATALOG}.gold.mask_sender(s STRING)
RETURN CASE WHEN is_account_group_member({sql_str(ANALYST_GROUP)}) THEN s ELSE 'REDACTED' END
""")
spark.sql(f"""
ALTER TABLE {CATALOG}.gold.transaction_features
ALTER COLUMN sender SET MASK {CATALOG}.gold.mask_sender
""")

# COMMAND ----------
# MAGIC %md ## 7. MLflow-tracked fraud model
import mlflow
from pyspark.ml.feature import VectorAssembler
from pyspark.ml.classification import LogisticRegression

mlflow.set_registry_uri("databricks-uc")
feat = spark.table(f"{CATALOG}.gold.transaction_features") \
    .select("amount","txns_last_hr","amt_last_hr","is_fraud").na.fill(0)
train = VectorAssembler(inputCols=["amount","txns_last_hr","amt_last_hr"],
                        outputCol="features").transform(feat)

with mlflow.start_run(run_name="fraud-lr"):
    lr = LogisticRegression(labelCol="is_fraud", featuresCol="features", maxIter=10)
    model = lr.fit(train)
    mlflow.log_metric("auc", model.summary.areaUnderROC)
    print("AUC:", model.summary.areaUnderROC)

# COMMAND ----------
# MAGIC %md Done. Explore lineage in Catalog Explorer and open a Genie space on gold.
