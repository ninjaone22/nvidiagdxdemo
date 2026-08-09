# -----------------------------------------------------------------------------
# Compute: a small single-node cluster for interactive build work, a DLT
# pipeline for the Silver->Gold medallion flow, and a serverless SQL warehouse
# for the analyst dashboard. All intentionally minimal to keep sandbox cost low.
# -----------------------------------------------------------------------------

data "databricks_spark_version" "lts" {
  provider          = databricks.workspace
  long_term_support = true
}

data "databricks_node_type" "smallest" {
  provider   = databricks.workspace
  local_disk = true
}

# Upload the ingestion/build notebook from ./notebooks into the workspace.
resource "databricks_notebook" "build" {
  provider = databricks.workspace
  source   = "${path.module}/notebooks/01_build_lakehouse.py"
  path     = "/Shared/meridianpay/01_build_lakehouse"
  language = "PYTHON"
}

resource "databricks_notebook" "dlt" {
  provider = databricks.workspace
  source   = "${path.module}/notebooks/02_dlt_pipeline.py"
  path     = "/Shared/meridianpay/02_dlt_pipeline"
  language = "PYTHON"
}

# Interactive cluster for hands-on exploration (auto-terminates to save money).
resource "databricks_cluster" "interactive" {
  provider                = databricks.workspace
  cluster_name            = "${var.prefix}-interactive"
  spark_version           = data.databricks_spark_version.lts.id
  node_type_id            = data.databricks_node_type.smallest.id
  autotermination_minutes = 20
  num_workers             = 0

  spark_conf = {
    "spark.databricks.cluster.profile" = "singleNode"
    "spark.master"                     = "local[*]"
  }
  custom_tags = { ResourceClass = "SingleNode" }
  data_security_mode = "SINGLE_USER"
  single_user_name   = var.workspace_admin_email
}

# DLT pipeline implementing Silver -> Gold with data-quality expectations.
resource "databricks_pipeline" "medallion" {
  provider    = databricks.workspace
  name        = "${var.prefix}-medallion"
  catalog     = databricks_catalog.meridianpay.name
  target      = databricks_schema.gold.name
  serverless  = true
  continuous  = false

  library {
    notebook {
      path = databricks_notebook.dlt.path
    }
  }

  configuration = {
    "source_catalog" = databricks_catalog.meridianpay.name
  }
}

# Serverless SQL warehouse for the analyst dashboard / Genie.
resource "databricks_sql_endpoint" "analyst" {
  provider                  = databricks.workspace
  name                      = "${var.prefix}-analyst-wh"
  cluster_size              = "2X-Small"
  auto_stop_mins            = 10
  enable_serverless_compute = true
  max_num_clusters          = 1
}
