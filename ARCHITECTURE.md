# MeridianPay Lakehouse — Architecture & Deployment Guide

A Terraform-provisioned Databricks-on-AWS environment for the MeridianPay
cross-border payments fraud mock project. This document covers the target
architecture, what Terraform provisions, the deployment process flow, and a
timeline for using it as interview prep.

> **Scope note.** This deploys a *real* Databricks E2 workspace into your own AWS
> account. It is production-shaped but sized for a sandbox. For pure interview
> prep with zero cloud cost, Databricks **Free Edition** is enough — use this
> Terraform when you want to *demonstrate* that you can stand up the platform
> the way a customer would, which is itself a strong SA signal.

---

## 1. System architecture

The environment follows the standard Databricks E2 "customer-managed VPC"
topology: the **control plane** is Databricks-hosted, the **compute plane** runs
in *your* AWS account, and data lives in *your* S3, governed by Unity Catalog.

```mermaid
flowchart TB
    subgraph DB["Databricks Control Plane (Databricks account)"]
        WS["Workspace UI / REST API"]
        UCM["Unity Catalog<br/>Metastore"]
        JOBS["Jobs / DLT<br/>orchestration"]
    end

    subgraph AWS["Your AWS Account"]
        subgraph VPC["Customer-managed VPC 10.60.0.0/16"]
            subgraph PRIV["Private subnets (2 AZs)"]
                CL["Interactive cluster<br/>+ serverless SQL"]
            end
            subgraph PUB["Public subnet"]
                NAT["NAT Gateway"]
            end
            SGEP["S3 Gateway Endpoint"]
        end
        subgraph S3["S3"]
            ROOT["Workspace root bucket"]
            UCB["Unity Catalog bucket<br/>bronze / silver / gold"]
        end
        IAMX["IAM cross-account role"]
        IAMUC["IAM UC storage role"]
    end

    ANALyst["Fraud analysts<br/>(DBSQL + Genie)"]

    WS -->|assumes| IAMX
    IAMX -->|launches compute| CL
    CL -->|read/write via| SGEP --> UCB
    CL --> ROOT
    UCM -->|governs| UCB
    IAMUC -->|scoped access| UCB
    CL --> NAT
    JOBS --> CL
    ANALyst --> WS
```

**Reading the diagram.** Databricks never holds your data — it assumes the
cross-account IAM role to *launch* compute in your VPC, and that compute reaches
S3 through a gateway endpoint (keeping bulk data traffic off the NAT). Unity
Catalog governs every table through a *separate*, narrowly scoped storage role.
That separation — compute credential vs. data credential — is the security story
you'll want to articulate in the architecture round.

---

## 2. Data architecture (medallion)

The lakehouse itself implements the fraud-analytics medallion flow from the mock
project. Terraform creates the catalog, schemas, governance functions, and the
DLT pipeline; the notebooks populate them.

```mermaid
flowchart LR
    SRC["Synthetic payments<br/>~1M txns, 5 corridors"]
    LAND["S3 landing<br/>JSON"]

    subgraph LH["Unity Catalog: meridianpay"]
        B["bronze<br/>raw (Auto Loader)"]
        S["silver<br/>cleansed + customer dim<br/>DLT expectations"]
        G["gold<br/>fraud aggregates<br/>velocity features"]
    end

    ML["MLflow<br/>fraud model (UC registry)"]
    DASH["DBSQL dashboard"]
    GENIE["AI/BI Genie"]

    SRC --> LAND --> B --> S --> G
    G --> ML
    G --> DASH
    G --> GENIE

    RF["Row filter:<br/>corridor scope"] -.governs.-> G
    CM["Column mask:<br/>sender redaction"] -.governs.-> G
```

The governance overlays on Gold — a row filter scoping analysts to permitted
corridors and a column mask redacting sender identifiers — are the concrete FSI
data-residency/PII demonstration. In a real cross-border deployment these become
region-scoped metastores and jurisdiction-aware policies.

Both overlays check membership of the group named by `analyst_group_name`.
Members see every corridor; non-members see only `unrestricted_corridors` and a
redacted `sender`. Keep that list a strict subset of `corridors` — if the filter
predicate matches every row (as `corridor LIKE 'US->%'` would, since every
generated corridor starts `US->`), the demo shows governance that isn't
governing anything.

---

## 3. What Terraform provisions

| Layer | Resources | File |
|---|---|---|
| Network | VPC, 2 private + 1 public subnet, IGW, NAT, route tables, SG, S3 endpoint | `network.tf` |
| IAM & storage | Cross-account role, UC storage role, root + UC S3 buckets w/ policies | `iam_s3.tf` |
| Workspace | MWS credentials, storage config, network config, E2 workspace | `workspace.tf` |
| Governance | Metastore, assignment, storage credential, external location, catalog, medallion schemas, landing volume, analyst group, grants | `unity_catalog.tf` |
| Compute | Interactive single-node cluster, serverless SQL warehouse, DLT pipeline, notebook uploads | `compute.tf` |
| Wiring | Providers/versions, variables, outputs, remote-state stub | `versions.tf`, `variables.tf`, `outputs.tf`, `backend.tf` |

---

## 4. Deployment process flow

Terraform applies in dependency order across two Databricks provider scopes
(account-level for the workspace, workspace-level for everything inside it).

```mermaid
sequenceDiagram
    autonumber
    participant U as You (terraform apply)
    participant AWS as AWS APIs
    participant ACC as Databricks Account API
    participant WSP as Databricks Workspace API

    U->>AWS: Create VPC, subnets, NAT, S3 buckets
    U->>AWS: Create cross-account + UC IAM roles
    Note over AWS: IAM propagation (eventual consistency)
    U->>ACC: Register credentials / storage / network config
    U->>ACC: Create E2 workspace
    ACC-->>U: workspace_url
    U->>ACC: Create metastore + assign to workspace
    U->>WSP: Storage credential + external location
    U->>WSP: Catalog + bronze/silver/gold schemas + grants
    U->>WSP: Cluster, SQL warehouse, DLT pipeline, notebooks
    WSP-->>U: Outputs (URL, catalog, pipeline id)
    Note over U,WSP: Manual: run notebook, start DLT, build dashboard, open Genie
```

The one implicit gotcha this ordering handles: IAM roles are eventually
consistent, so `databricks_mws_credentials` depends on the role policy to avoid a
race where Databricks validates a role that doesn't exist yet.

---

## 5. Timeline

Two views: the ~40-minute infra deploy, and the multi-week interview-prep arc
this infrastructure supports.

### 5a. Deployment (single session)

```mermaid
gantt
    title MeridianPay deploy session
    dateFormat HH:mm
    axisFormat %H:%M
    section Prep
    Set tfvars, OAuth SP        :a1, 00:00, 10m
    terraform init/plan         :a2, after a1, 5m
    section Apply
    Network + IAM + S3          :b1, after a2, 5m
    Workspace create            :b2, after b1, 12m
    Unity Catalog + compute     :b3, after b2, 8m
    section Populate
    Run build notebook          :c1, after b3, 10m
    Start DLT pipeline          :c2, after c1, 6m
    Dashboard + Genie           :c3, after c2, 10m
```

### 5b. Interview prep arc (maps to the mock-project phases)

```mermaid
gantt
    title Databricks SA interview prep
    dateFormat YYYY-MM-DD
    axisFormat %b %d
    section Environment
    Deploy (this repo) / Free Edition :done, e1, 2026-08-09, 2d
    section Build fluency
    Medallion + governance + ML       :f1, after e1, 7d
    section Rounds
    Recruiter screen (Ivan)           :milestone, m1, 2026-08-12, 0d
    Architecture round prep           :g1, 2026-08-16, 4d
    Coding round drills               :g2, after g1, 3d
    Hiring manager (Jeet)             :milestone, m2, 2026-08-20, 0d
    section Final
    Presentation deck + mock pitch    :h1, 2026-08-23, 5d
```

Adjust the dated arc to your actual loop dates; the sequence is what matters —
build fluency *before* the technical rounds so you're demonstrating, not
theorizing.

---

## 6. Prerequisites

- Terraform >= 1.5, AWS credentials for a sandbox account with admin.
- A Databricks account on the **E2 platform** (AWS) — the free trial works.
- An **account-admin service principal** with an OAuth secret
  (Account Console -> User management -> Service principals). Its
  `client_id`/`client_secret` go into `terraform.tfvars`.
- Your Databricks user email for `workspace_admin_email`.

## 7. Deploy

```bash
cp terraform.tfvars.example terraform.tfvars   # then edit
terraform init
terraform plan
terraform apply
```

Or via the Makefile: `make init plan apply` (`make help` lists every target).

State is local by default. `backend.tf` carries a commented S3 + DynamoDB block
with the bootstrap commands for when it needs to be shared.

> **First-apply caveat.** `compute.tf` reads workspace-scoped data sources
> (`databricks_spark_version`, `databricks_node_type`) through a provider whose
> `host` is an attribute of the workspace being created. Terraform cannot
> resolve those before the workspace exists, so the first run may need staging:
> `terraform apply -target=databricks_mws_workspaces.this` and then a plain
> `terraform apply`. Subsequent runs are unaffected.

When it finishes, `terraform output next_steps` prints the manual follow-ups
(run the notebook, start the pipeline, build the dashboard, open Genie).

## 8. Teardown

```bash
terraform destroy
```

Buckets use `force_destroy = true` and the metastore uses `force_destroy = true`,
so a single destroy cleans up. **Do this after each prep session** — a running
workspace with serverless SQL left on is the main cost risk.

## 9. Cost notes

Near-zero at rest: the cluster auto-terminates at 20 min, the SQL warehouse at
10 min, DLT is serverless and triggered (not continuous). The standing cost is
the **NAT gateway** (hourly) — which is why teardown between sessions matters.
The S3 gateway endpoint is free and cuts data-transfer cost.

## 10. Interview framing

What this repo lets you say, truthfully, in the loop:

> "I stood up a Databricks E2 workspace on AWS with Terraform — customer-managed
> VPC, cross-account IAM with the compute and Unity Catalog credentials
> separated, medallion catalog with row filters and column masking for
> jurisdiction and PII controls, a DLT pipeline with data-quality expectations,
> and an MLflow-tracked fraud model. I can walk through the IAM trust model or
> the governance policies at whatever depth you want."

That sentence covers infrastructure, security, data engineering, governance, and
ML lifecycle in one breath — and every clause is backed by code you can open.
