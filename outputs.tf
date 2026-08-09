output "workspace_url" {
  description = "URL of the deployed Databricks workspace"
  value       = databricks_mws_workspaces.this.workspace_url
}

output "workspace_id" {
  value = databricks_mws_workspaces.this.workspace_id
}

output "catalog_name" {
  value = databricks_catalog.meridianpay.name
}

output "unity_catalog_bucket" {
  value = aws_s3_bucket.unity_catalog.bucket
}

output "root_bucket" {
  value = aws_s3_bucket.root.bucket
}

output "sql_warehouse_id" {
  value = databricks_sql_endpoint.analyst.id
}

output "dlt_pipeline_id" {
  value = databricks_pipeline.medallion.id
}

output "next_steps" {
  value = <<-EOT
    Workspace ready. To finish the mock project:
      1. Open ${databricks_mws_workspaces.this.workspace_url}
      2. Run /Shared/meridianpay/01_build_lakehouse on the ${var.prefix}-interactive cluster
      3. Start the ${var.prefix}-medallion DLT pipeline
      4. Build a DBSQL dashboard on catalog 'meridianpay' using ${var.prefix}-analyst-wh
      5. Open a Genie space on meridianpay.gold
  EOT
}
