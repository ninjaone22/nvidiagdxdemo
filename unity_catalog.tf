# -----------------------------------------------------------------------------
# Unity Catalog: one metastore per region, backed by the UC bucket, assigned to
# the new workspace. Catalog/schema layout mirrors the medallion architecture
# from the MeridianPay mock project.
# NOTE: if your Databricks account already has a metastore in this region,
# set create_metastore = false pattern (import instead) — one metastore per
# region per account.
# -----------------------------------------------------------------------------

resource "databricks_metastore" "this" {
  provider      = databricks.account
  name          = "${var.prefix}-metastore-${var.aws_region}"
  region        = var.aws_region
  storage_root  = "s3://${aws_s3_bucket.unity_catalog.bucket}/metastore"
  owner         = var.workspace_admin_email
  force_destroy = true
}

resource "databricks_metastore_assignment" "this" {
  provider     = databricks.account
  metastore_id = databricks_metastore.this.id
  workspace_id = databricks_mws_workspaces.this.workspace_id
}

resource "databricks_storage_credential" "uc" {
  provider = databricks.workspace
  name     = "${var.prefix}-uc-credential"
  aws_iam_role {
    role_arn = aws_iam_role.unity_catalog.arn
  }
  depends_on = [databricks_metastore_assignment.this]
}

resource "databricks_external_location" "lakehouse" {
  provider        = databricks.workspace
  name            = "${var.prefix}-lakehouse"
  url             = "s3://${aws_s3_bucket.unity_catalog.bucket}/lakehouse"
  credential_name = databricks_storage_credential.uc.name
}

# --- Catalog + medallion schemas ---------------------------------------------

resource "databricks_catalog" "meridianpay" {
  provider     = databricks.workspace
  name         = "meridianpay"
  comment      = "Cross-border payments fraud lakehouse (interview mock project)"
  storage_root = "s3://${aws_s3_bucket.unity_catalog.bucket}/lakehouse/meridianpay"
  depends_on   = [databricks_external_location.lakehouse]
}

resource "databricks_schema" "bronze" {
  provider     = databricks.workspace
  catalog_name = databricks_catalog.meridianpay.name
  name         = "bronze"
  comment      = "Raw ingested transactions (Auto Loader landing)"
}

resource "databricks_schema" "silver" {
  provider     = databricks.workspace
  catalog_name = databricks_catalog.meridianpay.name
  name         = "silver"
  comment      = "Cleansed, conformed transactions joined to customer dim"
}

resource "databricks_schema" "gold" {
  provider     = databricks.workspace
  catalog_name = databricks_catalog.meridianpay.name
  name         = "gold"
  comment      = "Fraud aggregates and ML features"
}

# Auto Loader landing zone. Both notebooks address this as
# /Volumes/<catalog>/bronze/landing/transactions — 01_build_lakehouse writes the
# synthetic JSON here and the DLT pipeline streams it back out, so the volume
# has to exist before either runs.
resource "databricks_volume" "landing" {
  provider     = databricks.workspace
  name         = "landing"
  catalog_name = databricks_catalog.meridianpay.name
  schema_name  = databricks_schema.bronze.name
  volume_type  = "MANAGED"
  comment      = "Raw payment JSON landing zone for Auto Loader"
}

# --- Governance: grants demonstrating the FSI story --------------------------

resource "databricks_group" "fraud_analysts" {
  provider     = databricks.workspace
  display_name = var.analyst_group_name
}

resource "databricks_grants" "catalog" {
  provider = databricks.workspace
  catalog  = databricks_catalog.meridianpay.name
  grant {
    principal  = databricks_group.fraud_analysts.display_name
    privileges = ["USE_CATALOG", "USE_SCHEMA"]
  }
}

resource "databricks_grants" "gold" {
  provider = databricks.workspace
  schema   = "${databricks_catalog.meridianpay.name}.${databricks_schema.gold.name}"
  grant {
    principal  = databricks_group.fraud_analysts.display_name
    privileges = ["SELECT"]
  }
}
