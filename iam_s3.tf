# -----------------------------------------------------------------------------
# Cross-account IAM role Databricks assumes to launch compute in your account,
# plus the workspace root bucket and a separate Unity Catalog bucket.
# The databricks_* data sources generate the current canonical policies so
# they never drift from Databricks' published requirements.
# -----------------------------------------------------------------------------

resource "random_string" "suffix" {
  length  = 6
  upper   = false
  special = false
}

# --- Cross-account role (compute plane) --------------------------------------

data "databricks_aws_assume_role_policy" "this" {
  provider    = databricks.account
  external_id = var.databricks_account_id
}

data "databricks_aws_crossaccount_policy" "this" {
  provider = databricks.account
}

resource "aws_iam_role" "cross_account" {
  name               = "${var.prefix}-crossaccount"
  assume_role_policy = data.databricks_aws_assume_role_policy.this.json
  tags               = var.tags
}

resource "aws_iam_role_policy" "cross_account" {
  name   = "${var.prefix}-crossaccount-policy"
  role   = aws_iam_role.cross_account.id
  policy = data.databricks_aws_crossaccount_policy.this.json
}

# --- Workspace root bucket (DBFS root) ---------------------------------------

resource "aws_s3_bucket" "root" {
  bucket        = "${var.prefix}-root-${random_string.suffix.result}"
  force_destroy = true
  tags          = var.tags
}

resource "aws_s3_bucket_public_access_block" "root" {
  bucket                  = aws_s3_bucket.root.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

data "databricks_aws_bucket_policy" "root" {
  provider = databricks.account
  bucket   = aws_s3_bucket.root.bucket
}

resource "aws_s3_bucket_policy" "root" {
  bucket     = aws_s3_bucket.root.id
  policy     = data.databricks_aws_bucket_policy.root.json
  depends_on = [aws_s3_bucket_public_access_block.root]
}

# --- Unity Catalog bucket + storage-credential role --------------------------

resource "aws_s3_bucket" "unity_catalog" {
  bucket        = "${var.prefix}-uc-${random_string.suffix.result}"
  force_destroy = true
  tags          = var.tags
}

resource "aws_s3_bucket_public_access_block" "unity_catalog" {
  bucket                  = aws_s3_bucket.unity_catalog.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

data "aws_caller_identity" "current" {}

data "aws_partition" "current" {}

locals {
  uc_role_name = "${var.prefix}-uc-access"
  # Partition comes from the data source rather than a literal "aws" so the
  # self-assume trust still resolves in GovCloud/China partitions.
  uc_role_arn = "arn:${data.aws_partition.current.partition}:iam::${data.aws_caller_identity.current.account_id}:role/${local.uc_role_name}"
}

# UC storage credentials use a self-assuming role trusted by the Databricks
# UC master role, scoped by an external ID = your Databricks account ID.
data "aws_iam_policy_document" "uc_assume" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = [var.unity_catalog_master_role_arn]
    }
    condition {
      test     = "StringEquals"
      variable = "sts:ExternalId"
      values   = [var.databricks_account_id]
    }
  }
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]
    principals {
      type        = "AWS"
      identifiers = ["arn:${data.aws_partition.current.partition}:iam::${data.aws_caller_identity.current.account_id}:root"]
    }
    condition {
      test     = "ArnEquals"
      variable = "aws:PrincipalArn"
      values   = [local.uc_role_arn]
    }
  }
}

resource "aws_iam_role" "unity_catalog" {
  name               = local.uc_role_name
  assume_role_policy = data.aws_iam_policy_document.uc_assume.json
  tags               = var.tags
}

data "aws_iam_policy_document" "uc_access" {
  statement {
    effect = "Allow"
    actions = [
      "s3:GetObject",
      "s3:PutObject",
      "s3:DeleteObject",
      "s3:ListBucket",
      "s3:GetBucketLocation",
      "s3:GetLifecycleConfiguration",
      "s3:PutLifecycleConfiguration"
    ]
    resources = [
      aws_s3_bucket.unity_catalog.arn,
      "${aws_s3_bucket.unity_catalog.arn}/*"
    ]
  }
  statement {
    effect    = "Allow"
    actions   = ["sts:AssumeRole"]
    resources = [local.uc_role_arn]
  }
}

resource "aws_iam_role_policy" "unity_catalog" {
  name   = "${var.prefix}-uc-access-policy"
  role   = aws_iam_role.unity_catalog.id
  policy = data.aws_iam_policy_document.uc_access.json
}
