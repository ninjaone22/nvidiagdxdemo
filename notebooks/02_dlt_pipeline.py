# Databricks notebook source
# MAGIC %md
# MAGIC # MeridianPay — DLT Medallion Pipeline
# MAGIC Auto Loader Bronze -> Silver (expectations) -> Gold aggregates.
# MAGIC Deployed by Terraform as the `meridianpay-medallion` pipeline.

# COMMAND ----------
import dlt
from pyspark.sql import functions as F


# Terraform passes these through the pipeline's `configuration` map, which DLT
# surfaces as Spark conf. Defaults keep the pipeline runnable if it is ever
# created by hand rather than by Terraform.
def conf(key, default):
    try:
        value = spark.conf.get(f"spark.meridianpay.{key}")
    except Exception:
        return default
    return value or default


CATALOG = conf("catalog", "meridianpay")
corridors = [c.strip() for c in conf("corridors", "US->MX,US->EU,US->BR,US->IN,US->PH").split(",") if c.strip()]
known_corridors = ", ".join("'" + c.replace("'", "''") + "'" for c in corridors)

# COMMAND ----------
@dlt.table(comment="Raw transactions ingested via Auto Loader")
def bronze_transactions():
    return (
        spark.readStream.format("cloudFiles")
        .option("cloudFiles.format", "json")
        .load(f"/Volumes/{CATALOG}/bronze/landing/transactions")
    )

# COMMAND ----------
@dlt.table(comment="Cleansed, conformed transactions")
@dlt.expect_or_drop("valid_amount", "amount > 0")
@dlt.expect_or_drop("has_txn_id", "txn_id IS NOT NULL")
@dlt.expect("known_corridor", f"corridor IN ({known_corridors})")
def silver_transactions():
    return (
        dlt.read_stream("bronze_transactions")
        .dropDuplicates(["txn_id"])
        .withColumn("event_ts", F.to_timestamp("event_ts"))
    )

# COMMAND ----------
@dlt.table(comment="Fraud rate by corridor and hour")
def gold_fraud_by_corridor():
    return (
        dlt.read("silver_transactions")
        .groupBy("corridor", F.date_trunc("hour", "event_ts").alias("hr"))
        .agg(
            F.avg("is_fraud").alias("fraud_rate"),
            F.count("*").alias("txn_count"),
            F.sum("amount").alias("total_amount"),
        )
    )
