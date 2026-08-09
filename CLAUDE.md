# CLAUDE.md — Working brief for Claude Code

## What this repo is
Terraform that provisions a Databricks E2 workspace on AWS plus a Unity Catalog
medallion lakehouse ("MeridianPay", a cross-border payments fraud mock project).
Full design rationale is in `ARCHITECTURE.md`. Two Databricks notebooks under
`notebooks/` populate the lakehouse and define the DLT pipeline.

## Current state
- All `.tf` files formatted (`terraform fmt -recursive`) and passing
  `terraform validate` against **databricks v1.124.0**, aws v5.100.0, random
  v3.9.0. The pin is still `~> 1.60`; nothing in the config needed adjusting for
  the newer provider, contrary to the earlier concern about `databricks_pipeline`
  / `databricks_sql_endpoint` / UC grant schema drift.
- `.terraform.lock.hcl` is **committed** (root module — pin the hashes).
- Backend is still local state. `backend.tf` holds a commented S3 + DynamoDB
  block with the out-of-band bootstrap commands; uncomment and
  `terraform init -migrate-state` when it needs to be shared.
- `terraform plan` has **never been run** — it needs real Databricks account and
  AWS credentials, which the authoring environment does not have. Treat
  everything below "validate" as unverified against live APIs.
- CI (`.github/workflows/terraform.yml`) runs fmt + validate on PR. `Makefile`
  wraps the common commands. `.pre-commit-config.yaml` adds fmt/validate/tflint.

## Known unverified risks (would surface on first `plan`/`apply`)
1. `data.databricks_spark_version` / `data.databricks_node_type` in `compute.tf`
   are workspace-scoped, and the workspace provider's `host` comes from
   `databricks_mws_workspaces.this.workspace_url`. Terraform cannot read those
   data sources until the workspace exists, so the first `plan` may need
   `-target` staging (network/IAM/workspace first, then the rest).
2. One metastore per region per account. If the target account already has a
   metastore in `aws_region`, `databricks_metastore.this` will conflict — import
   the existing one instead of creating.
3. `databricks_pipeline` uses `target`; newer provider versions prefer `schema`
   for UC pipelines. Both currently validate.

## Remaining tasks
1. Run `terraform plan` against a real sandbox and fix whatever the three risks
   above turn into.
2. Split into modules (`network/`, `workspace/`, `unity-catalog/`, `compute/`).
   Do this *before* the state moves to S3 — it rewrites resource addresses and
   needs `moved` blocks or state surgery.
3. Add `tfsec`/`checkov` to CI (pre-commit already runs `tflint`).
4. Consider granting the analyst group `READ VOLUME` on `bronze.landing` if
   anyone other than the admin needs to inspect raw files.

## Guardrails
- Keep it sandbox-cheap: cluster/SQL auto-terminate, DLT triggered not
  continuous, NAT is the only idle cost. Don't introduce always-on compute.
- Never commit `terraform.tfvars` or any real credential.
- `force_destroy = true` is intentional on the buckets and metastore for easy
  teardown — keep it for this sandbox.
- Nothing user-facing should hardcode the catalog name, the analyst group, or
  the corridor list. Terraform owns those (`variables.tf`) and passes them to
  both notebooks as `spark.meridianpay.*` conf; the notebooks read them with
  defaults so they still run standalone.
- The Gold row filter must name an actual corridor subset. A predicate like
  `corridor LIKE 'US->%'` matches every row the generator produces, so it looks
  like governance while filtering nothing.

## Prereqs to actually apply
Databricks E2 account, an account-admin service principal (OAuth client
id/secret), and AWS creds for a sandbox account. See `ARCHITECTURE.md` §6.
