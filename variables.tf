variable "prefix" {
  description = "Name prefix for all resources"
  type        = string
  default     = "meridianpay"
}

variable "aws_region" {
  description = "AWS region for the workspace"
  type        = string
  default     = "us-west-2"
}

variable "databricks_account_id" {
  description = "Databricks account ID (from accounts.cloud.databricks.com)"
  type        = string
}

variable "databricks_client_id" {
  description = "OAuth client ID of an account-admin service principal"
  type        = string
  sensitive   = true
}

variable "databricks_client_secret" {
  description = "OAuth client secret of the service principal"
  type        = string
  sensitive   = true
}

variable "vpc_cidr" {
  description = "CIDR for the workspace VPC"
  type        = string
  default     = "10.60.0.0/16"
}

variable "workspace_admin_email" {
  description = "Email of the user to grant workspace/catalog admin rights (your Databricks user)"
  type        = string
}

variable "unity_catalog_master_role_arn" {
  description = <<-EOT
    ARN of the Databricks-owned Unity Catalog master role that the UC storage
    credential role trusts. The default is the AWS *commercial* partition value
    published by Databricks. Other partitions differ — GovCloud in particular
    uses a different account and role name — so override this if you are not
    deploying into commercial AWS. Confirm the current value in the Databricks
    docs for your partition before applying.
  EOT
  type        = string
  default     = "arn:aws:iam::414351767826:role/unity-catalog-prod-UCMasterRole-14S5ZJVKOTYTL"
}

variable "analyst_group_name" {
  description = "Databricks group granted read access to Gold; also the group the row filter and column mask check membership against"
  type        = string
  default     = "fraud-analysts"
}

variable "corridors" {
  description = "Payment corridors the synthetic generator produces and the row filter scopes analysts to"
  type        = list(string)
  default     = ["US->MX", "US->EU", "US->BR", "US->IN", "US->PH"]
}

variable "unrestricted_corridors" {
  description = <<-EOT
    Corridors visible to principals *outside* the analyst group. The Gold row
    filter returns all rows for group members and only these corridors for
    everyone else, which is what makes the jurisdiction-scoping demo actually
    filter something. Set to [] to deny non-members entirely.
  EOT
  type        = list(string)
  default     = ["US->MX"]
}

variable "tags" {
  description = "Tags applied to all AWS resources"
  type        = map(string)
  default = {
    Project     = "meridianpay-interview-prep"
    Environment = "sandbox"
    ManagedBy   = "terraform"
  }
}
