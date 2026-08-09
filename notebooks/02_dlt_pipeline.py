# Databricks notebook source
# MAGIC %md
# MAGIC # MeridianPay — DLT Medallion Pipeline
# MAGIC Auto Loader Bronze -> Silver (expectations) -> Gold aggregates.
# MAGIC Deployed by Terraform as the `meridianpay-medallion` pipeline.

# COMMAND ----------
import dlt
from pyspark.sql import functions as F

CATALOG = spark.conf.get("source_catalog", "meridianpay")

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
@dlt.expect("known_corridor", "corridor LIKE 'US->%'")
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
