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

variable "tags" {
  description = "Tags applied to all AWS resources"
  type        = map(string)
  default = {
    Project     = "meridianpay-interview-prep"
    Environment = "sandbox"
    ManagedBy   = "terraform"
  }
}
