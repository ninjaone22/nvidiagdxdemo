# MeridianPay — Databricks Lakehouse on AWS

Terraform that stands up a Databricks E2 workspace in your own AWS account with
a customer-managed VPC, then builds a Unity Catalog medallion lakehouse for
"MeridianPay", a cross-border payments fraud mock project.

`ARCHITECTURE.md` has the full design rationale, diagrams, and deployment
timeline. `CLAUDE.md` is the working brief: current state, known risks, and what
is left to do.

## What you get

- Customer-managed VPC (2 private subnets, NAT, S3 gateway endpoint)
- Cross-account IAM role for compute, plus a *separate* narrowly scoped Unity
  Catalog storage role — the compute-credential / data-credential split is the
  security story worth walking through
- `meridianpay` catalog with `bronze` / `silver` / `gold` schemas and a
  `bronze.landing` volume for Auto Loader
- Row filter (corridor scoping) and column mask (sender redaction) on Gold
- Triggered serverless DLT pipeline with data-quality expectations
- Auto-terminating interactive cluster and a 2X-Small serverless SQL warehouse

## Quick start

```bash
cp terraform.tfvars.example terraform.tfvars   # then edit
make init
make plan
make apply
```

`terraform output next_steps` prints the manual follow-ups: run the build
notebook, start the DLT pipeline, build the dashboard, open Genie.

`make help` lists the rest of the targets.

## Prerequisites

Terraform >= 1.5, AWS credentials for a sandbox account with admin, a Databricks
E2 account, and an account-admin service principal with an OAuth secret. Details
in `ARCHITECTURE.md` §6.

## Cost

Near-zero at rest — the cluster auto-terminates at 20 minutes, the warehouse at
10, and DLT is triggered rather than continuous. The NAT gateway bills hourly
regardless, so run `make destroy` after each session.

## Repo layout

| File | Contains |
|---|---|
| `network.tf` | VPC, subnets, NAT, routes, security group, S3 endpoint |
| `iam_s3.tf` | Cross-account role, UC storage role, root + UC buckets |
| `workspace.tf` | MWS credentials/storage/network configs, E2 workspace |
| `unity_catalog.tf` | Metastore, credential, external location, catalog, schemas, volume, grants |
| `compute.tf` | Cluster, SQL warehouse, DLT pipeline, notebook uploads |
| `backend.tf` | Commented S3 + DynamoDB remote-state stub |
| `versions.tf` `variables.tf` `outputs.tf` | Providers, inputs, outputs |
| `notebooks/` | Lakehouse build notebook and the DLT pipeline definition |

## Status

`terraform fmt` and `terraform validate` pass. `terraform plan` has not been run
against live APIs — see the known-risks section of `CLAUDE.md` before your first
apply.
