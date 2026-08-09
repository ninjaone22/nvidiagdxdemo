# -----------------------------------------------------------------------------
# State backend.
#
# This sandbox runs on local state by default so a fresh clone can `terraform
# init` with no prerequisites. For anything shared — a second machine, CI, or a
# teammate — uncomment the block below and migrate.
#
# The backend block cannot use variables or interpolation, so the bucket and
# table names are literals. Create them once, out of band:
#
#   aws s3api create-bucket \
#     --bucket meridianpay-tfstate-<unique-suffix> \
#     --region us-west-2 \
#     --create-bucket-configuration LocationConstraint=us-west-2
#   aws s3api put-bucket-versioning \
#     --bucket meridianpay-tfstate-<unique-suffix> \
#     --versioning-configuration Status=Enabled
#   aws dynamodb create-table \
#     --table-name meridianpay-tflock \
#     --attribute-definitions AttributeName=LockID,AttributeType=S \
#     --key-schema AttributeName=LockID,KeyType=HASH \
#     --billing-mode PAY_PER_REQUEST \
#     --region us-west-2
#
# Then `terraform init -migrate-state` to move the existing local state up.
#
# Note: on AWS provider 5.x / Terraform 1.9, DynamoDB locking via
# `dynamodb_table` is the supported path. Terraform 1.10+ can instead use
# `use_lockfile = true` for S3-native locking and drop the table entirely.
# -----------------------------------------------------------------------------

# terraform {
#   backend "s3" {
#     bucket         = "meridianpay-tfstate-<unique-suffix>"
#     key            = "meridianpay/terraform.tfstate"
#     region         = "us-west-2"
#     dynamodb_table = "meridianpay-tflock"
#     encrypt        = true
#   }
# }
