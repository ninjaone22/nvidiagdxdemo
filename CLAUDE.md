# CLAUDE.md — Working brief for Claude Code

## What this repo is
Terraform that provisions a Databricks E2 workspace on AWS plus a Unity Catalog
medallion lakehouse ("MeridianPay", a cross-border payments fraud mock project).
Full design rationale is in `ARCHITECTURE.md`. Two Databricks notebooks under
`notebooks/` populate the lakehouse and define the DLT pipeline.

## Current state
- All `.tf` files written and internally consistent; provider pinned to
  databricks ~> 1.60, aws ~> 5.0.
- NOT yet run through `terraform init/plan/validate` — no provider binaries were
  available in the authoring environment.
- No backend configured (local state only).
- No CI, no pre-commit, no `.gitignore`.

## First tasks (in order)
1. `terraform fmt -recursive` and fix any drift.
2. `terraform init` then `terraform validate` — resolve any provider schema
   mismatches (the Databricks provider changes resource args across minor
   versions; `databricks_pipeline`, `databricks_sql_endpoint`, and the UC
   grant blocks are the likeliest to need adjustment).
3. Add `.gitignore` (`.terraform/`, `*.tfstate*`, `terraform.tfvars`,
   `*.tfvars` except the example, `.terraform.lock.hcl` — decide policy).
4. Add a remote backend stub (S3 + DynamoDB lock) behind a commented block.
5. Verify the UC master-role ARN in `iam_s3.tf` for the target partition
   (value shown is AWS commercial; GovCloud differs).

## Nice-to-haves
- Split into modules (`network/`, `workspace/`, `unity-catalog/`, `compute/`).
- `pre-commit` with `terraform fmt`, `tflint`, `tfsec`/`checkov`.
- GitHub Actions: `fmt` + `validate` + `plan` on PR.
- A `Makefile` (`make plan`, `make apply`, `make destroy`).
- Parameterize the corridor list and row-filter group name.

## Guardrails
- Keep it sandbox-cheap: cluster/SQL auto-terminate, DLT triggered not
  continuous, NAT is the only idle cost. Don't introduce always-on compute.
- Never commit `terraform.tfvars` or any real credential.
- `force_destroy = true` is intentional on the buckets and metastore for easy
  teardown — keep it for this sandbox.

## Prereqs to actually apply
Databricks E2 account, an account-admin service principal (OAuth client
id/secret), and AWS creds for a sandbox account. See `ARCHITECTURE.md` §6.
