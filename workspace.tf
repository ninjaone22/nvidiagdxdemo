# -----------------------------------------------------------------------------
# Databricks E2 workspace: register the credential, storage, and network
# configurations with the account API, then create the workspace.
# -----------------------------------------------------------------------------

resource "databricks_mws_credentials" "this" {
  provider         = databricks.account
  credentials_name = "${var.prefix}-credentials"
  role_arn         = aws_iam_role.cross_account.arn

  # IAM is eventually consistent; give the role time to propagate.
  depends_on = [aws_iam_role_policy.cross_account]
}

resource "databricks_mws_storage_configurations" "this" {
  provider                   = databricks.account
  account_id                 = var.databricks_account_id
  storage_configuration_name = "${var.prefix}-storage"
  bucket_name                = aws_s3_bucket.root.bucket
}

resource "databricks_mws_networks" "this" {
  provider           = databricks.account
  account_id         = var.databricks_account_id
  network_name       = "${var.prefix}-network"
  vpc_id             = aws_vpc.this.id
  subnet_ids         = aws_subnet.private[*].id
  security_group_ids = [aws_security_group.databricks.id]
}

resource "databricks_mws_workspaces" "this" {
  provider                 = databricks.account
  account_id               = var.databricks_account_id
  workspace_name           = "${var.prefix}-workspace"
  aws_region               = var.aws_region
  credentials_id           = databricks_mws_credentials.this.credentials_id
  storage_configuration_id = databricks_mws_storage_configurations.this.storage_configuration_id
  network_id               = databricks_mws_networks.this.network_id
  pricing_tier             = "PREMIUM"

  token {
    comment = "terraform-managed"
  }
}
