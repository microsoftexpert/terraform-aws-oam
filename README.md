# 🟧 AWS **CloudWatch Observability Access Manager (OAM)** Terraform Module

> **Shares CloudWatch metrics, Logs, X-Ray traces, and Application Signals/Insights data from source accounts into a central monitoring account — without copying any data — via a secure-by-default sink, sink policy, and per-account links.** Built for the AWS provider **v6.x**.

[![Terraform](https://img.shields.io/badge/Terraform-%3E%3D1.12-7B42BC)](https://www.terraform.io)
[![aws](https://img.shields.io/badge/aws-6.x-FF9900)](https://registry.terraform.io/providers/hashicorp/aws/latest)
[![module](https://img.shields.io/badge/module-v1.0.0-1F6FEB)](#)
[![type](https://img.shields.io/badge/type-composite-8957E5)](#)
[![resources](https://img.shields.io/badge/resources-3-2E7D32)](#)

---

## 🧩 Overview

- 🎯 **One module, both sides of the boundary.** Set `create_sink = true` in the central **monitoring account** to create the `aws_oam_sink` keystone plus its resource policy; set `create_sink = false` in every **source/member account** and populate `links` to create the `aws_oam_link` resources that share telemetry into that sink.
- 🔒 **Default-deny sink policy.** A fresh sink accepts **zero** links until `sink_policy_principals` is populated — no `aws_oam_sink_policy` is rendered at all until then, rather than a permissive placeholder.
- 🚫 **Never a wildcard principal.** The generated sink policy always scopes `Principal` to explicit 12-digit account IDs (`arn:aws:iam::<acct>:root`) or an `aws:PrincipalOrgID` condition derived from an AWS Organization ID/ARN you supply — it has no code path that emits `"*"` unconditionally.
- 📊 **Least data-type sharing.** `sink_policy_resource_types` defaults to `AWS::CloudWatch::Metric` + `AWS::Logs::LogGroup` only; X-Ray traces, Application Insights, and Internet Monitor data require an explicit opt-in, both on the sink policy and on each link's own `resource_types`.
- 🔗 **`links` is a real `for_each` collection.** Keyed by a caller-supplied stable string, each entry owns its own `sink_identifier`, `resource_types`, `label_template`, and optional log-group/metric filters — one call can create links to multiple sinks or multiple filtered views.
- 🧭 **No cross-account provider aliasing.** Unlike `terraform-aws-vpc-peering`, every OAM resource lives in a single account/Region and the three resource types reference each other purely by ARN — call this module once per account, passing the sink's `arn` output across the account boundary as a literal string.
- 🏷️ **Tags on every taggable resource.** `var.tags` flows to the sink and to every link; the sink policy is not taggable (AWS does not expose a `tags` argument on it).

> 💡 **Why it matters:** Cross-account observability is a classic "who is allowed to see what, from where" problem. Modeling the sink, its policy, and every link through one deeply-typed module means a complete, auditable, least-privilege sharing relationship is described the same way from either side of the account boundary — instead of hand-rolled sink-policy JSON drifting independently at every call site.

---

## ❤️ Support this project

If these Terraform modules have been helpful to you or your organization, I'd appreciate your support in any of the following ways:

- ⭐ **Star this repository** to help others discover this Terraform module.
- 🤝 **Connect with me on LinkedIn:** [linkedin.com/in/microsoftexpert](https://www.linkedin.com/in/microsoftexpert)
- ☕ **Buy me a coffee:** [buymeacoffee.com/microsoftexpert](https://buymeacoffee.com/microsoftexpert)

Whether it's a star, a professional connection, or a coffee, every gesture helps keep these modules actively maintained and continually improving. Thank you for being part of the community!

---

## 🗺️ Where this fits in the family

`terraform-aws-oam` is a **security/observability** module that spans account boundaries by design. It consumes nothing from other infrastructure modules directly — its only cross-boundary input is a sink ARN, passed as a plain string across the account boundary — and the telemetry it shares (log groups, metrics) is owned entirely by other modules in each source account.

```mermaid
flowchart LR
 subgraph mon["Monitoring account"]
 direction TB
 oamMon["terraform-aws-oam<br/>(create_sink = true)<br/>sink + sink_policy"]
 end

 subgraph srcA["Source account A"]
 direction TB
 logsA["terraform-aws-cloudwatch-log-group"]
 oamA["terraform-aws-oam<br/>(create_sink = false)<br/>links"]
 end

 subgraph srcB["Source account B"]
 direction TB
 logsB["terraform-aws-cloudwatch-log-group"]
 oamB["terraform-aws-oam<br/>(create_sink = false)<br/>links"]
 end

 oamMon -->|"arn (sink_identifier)"| oamA
 oamMon -->|"arn (sink_identifier)"| oamB
 logsA -.->|"metrics / log groups visible via link"| oamA
 logsB -.->|"metrics / log groups visible via link"| oamB
 oamA -->|"link ARN"| oamMon
 oamB -->|"link ARN"| oamMon

 style oamMon fill:#FF9900,color:#fff,stroke:#cc7a00,stroke-width:2px
```

---

## 🧬 What this module builds

```mermaid
flowchart TD
 subgraph mod["terraform-aws-oam"]
 direction TB
 sink["aws_oam_sink.this<br/>count = create_sink ? 1: 0<br/>(keystone)"]
 policy["aws_oam_sink_policy.this<br/>count = create_sink and<br/>len(sink_policy_principals) &gt; 0 ? 1: 0"]
 link["aws_oam_link.this<br/>for_each = var.links"]
 end

 sink --> policy
 policy -.->|"depends_on<br/>(closes AWS-documented race)"| link

 style sink fill:#FF9900,color:#fff,stroke:#cc7a00,stroke-width:2px
```

| Resource | Count/for_each | Created when |
|---|---|---|
| `aws_oam_sink.this` | `count` (0 or 1) | `create_sink = true` |
| `aws_oam_sink_policy.this` | `count` (0 or 1) | `create_sink = true` AND `sink_policy_principals` is non-empty |
| `aws_oam_link.this` | `for_each` over `var.links` | one per entry in `links` |

> ℹ️ `aws_oam_sink.this` is `count`-gated rather than `for_each`-keyed because it is a single optional keystone toggle (which side of the pattern this invocation plays), not a repeating child collection — `for_each` is reserved for `links`, which genuinely is a keyed collection.

---

## ✅ Provider / Versions

| Requirement | Version |
|---|---|
| Terraform | `>= 1.12.0` |
| `hashicorp/aws` | `>= 6.0, < 7.0` |

The module declares only a `required_providers` block (`providers.tf`) and inherits the caller's configured provider. There is **no `provider {}` block** and **no credential variable** — credentials, `region`, and `default_tags` all resolve through the standard AWS chain in the **caller's** provider configuration (env vars → SSO/shared credentials → `assume_role` → instance profile / IRSA → OIDC web identity). Because every OAM resource is single-account/single-Region, this module needs no `configuration_aliases`.

---

## 🔑 Required IAM Permissions

Split by **which side of the pattern this invocation manages** — the two sides almost always run as separate pipeline executions against separate AWS accounts, so these are typically held by two different CI/CD roles.

### Monitoring-account side (`create_sink = true`)

| Action | Required for | Notes |
|---|---|---|
| `oam:CreateSink` | Create the sink | — |
| `oam:GetSink`, `oam:ListSinks` | Plan / state refresh | Read-only |
| `oam:DeleteSink` | Destroy | — |
| `oam:PutSinkPolicy`, `oam:GetSinkPolicy` | Sink policy management | Required as soon as `sink_policy_principals` is non-empty |
| `oam:DeleteSinkPolicy` | Removing all authorized principals | — |
| `oam:TagResource`, `oam:UntagResource`, `oam:ListTagsForResource` | Tagging the sink | — |

### Source/member-account side (`create_sink = false`, or `links` populated in a self-monitoring account)

| Action | Required for | Notes |
|---|---|---|
| `oam:CreateLink` | Create a link | Fails with `AccessDeniedException` until the sink policy authorizes this account/org |
| `oam:GetLink`, `oam:ListAttachedLinks` | Plan / state refresh | Read-only |
| `oam:UpdateLink` | Change `resource_types` / `link_configuration` in place | Not force-new — see Architecture Notes |
| `oam:DeleteLink` | Destroy | — |
| `oam:TagResource`, `oam:UntagResource`, `oam:ListTagsForResource` | Tagging the link | — |

> ⚠️ **No `iam:PassRole`, no service-linked role.** OAM does not assume an execution role on the caller's behalf in either direction. **Dual-account gate:** `oam:CreateLink` in the source account succeeds only once the monitoring-account principal has used `oam:PutSinkPolicy` to authorize that account/org — both permission sets, held by two different principals, must be satisfied.

---

## 📋 AWS Prerequisites

- **No service-linked role** is required for OAM.
- **No account-level opt-in** is required — OAM is available by default wherever the service is offered.
- **This is inherently a multi-account pattern.** The sink lives in the central monitoring/observability account; links are created **from** each source/member account, **pointing at** the sink's ARN. Sequence your pipeline so the monitoring account's sink + policy apply **before** any source account attempts to create a link.
- **`resource_types` valid values** (confirmed against `hashicorp/aws` v6.54.0 and the AWS OAM API): `AWS::CloudWatch::Metric`, `AWS::Logs::LogGroup`, `AWS::XRay::Trace`, `AWS::ApplicationInsights::Application`, `AWS::InternetMonitor::Monitor`.
- **Region-scoped.** A sink and its links are Region-specific — sharing telemetry from three source Regions into three separate monitoring-account sinks needs three link entries (and three sinks). No `region` module variable is declared; use a separate provider/root-module invocation per Region per the standard Region model.
- **Quotas:** default per-account limits apply to sinks-per-account, links-per-sink, and links-per-source-account. Verify current values in Service Quotas before a large, many-account Organization-wide rollout.

---

## 📁 Module Structure

```
terraform-aws-oam/
├── providers.tf # required_providers (aws >= 6.0, < 7.0); no provider block; no configuration_aliases
├── variables.tf # name → create_sink → sink_policy_principals → sink_policy_resource_types → links → tags → timeouts
├── main.tf # sink.this (count) + sink_policy.this (count) + link.this (for_each)
├── outputs.tf # id + arn + sink_id + sink_policy_arn + links + tags_all
├── README.md # this file
└── SCOPE.md # in/out-of-scope, IAM permissions, prerequisites, gotchas
```

---

## ⚙️ Quick Start

**Monitoring account:**

```hcl
module "oam_monitoring" {
  source = "git::https://github.com/microsoftexpert/tf_mod_aws_oam?ref=v1.0.0"

  name        = "casey-central-observability-sink"
  create_sink = true

  sink_policy_principals = [
    "111111111111", # dev account
    "222222222222", # prod account
  ]

  tags = {
    Environment = "shared-services"
    Owner       = "cloud-infrastructure"
  }
}
```

**Source account** (wiring the monitoring account's `arn` output in as a literal string, since the two calls run in different accounts):

```hcl
module "oam_source" {
  source = "git::https://github.com/microsoftexpert/tf_mod_aws_oam?ref=v1.0.0"

  name        = "casey-source-account-oam"
  create_sink = false

  links = {
    central = {
      sink_identifier = "arn:aws:oam:us-east-1:333333333333:sink/abc12345-1111-2222-3333-444455556666"
      resource_types  = ["AWS::CloudWatch::Metric", "AWS::Logs::LogGroup"]
    }
  }

  tags = {
    Environment = "prod"
  }
}
```

---

## 🔌 Cross-Module Contract

### Consumes

| Input | Type | Source module |
|---|---|---|
| `sink_policy_principals[*]` | `string` (account id, or Organization id/ARN) | Account/Organization inventory (not a Terraform module) |
| `links[*].sink_identifier` | `string` (sink ARN) | Another `terraform-aws-oam` invocation (`create_sink = true`) in the monitoring account |

### Emits

| Output | Description | Consumed by |
|---|---|---|
| `id` / `arn` | Sink id/ARN (`create_sink = true` only; `null` otherwise) | Source-account `links[*].sink_identifier` — the primary cross-account reference |
| `sink_id` | AWS-generated id embedded in the sink ARN | Diagnostics, console deep-links |
| `sink_policy_arn` | ARN the sink policy is attached to (`null` until authorized) | Confirms the default-deny gate has been lifted |
| `links` | Map of each link's `id`/`arn`/`label`/`link_id`/`sink_arn`/`tags_all` | Wiring checks; audit/governance |
| `tags_all` | All tags on the sink incl. provider `default_tags` | governance/audit |

---

## 📚 Example Library (copy-paste)

<details>
<summary><strong>1 · Minimal monitoring-account sink (no links authorized yet)</strong></summary>

```hcl
module "oam_sink" {
  source      = "git::https://github.com/microsoftexpert/tf_mod_aws_oam?ref=v1.0.0"
  name        = "casey-observability-sink"
  create_sink = true
  # sink_policy_principals left empty — secure-by-default, no source account can link yet
}
```
</details>

<details>
<summary><strong>2 · Sink authorizing two specific source accounts</strong></summary>

```hcl
module "oam_sink" {
  source      = "git::https://github.com/microsoftexpert/tf_mod_aws_oam?ref=v1.0.0"
  name        = "casey-observability-sink"
  create_sink = true

  sink_policy_principals = ["111111111111", "222222222222"]
}
```
</details>

<details>
<summary><strong>3 · Sink authorizing an entire AWS Organization</strong></summary>

```hcl
module "oam_sink" {
  source      = "git::https://github.com/microsoftexpert/tf_mod_aws_oam?ref=v1.0.0"
  name        = "casey-observability-sink"
  create_sink = true

  sink_policy_principals = ["o-abc1234567"] # every account in this AWS Organization
}
```
</details>

<details>
<summary><strong>4 · Sink policy scoped by an Organizations ARN instead of a bare org id</strong></summary>

```hcl
module "oam_sink" {
  source      = "git::https://github.com/microsoftexpert/tf_mod_aws_oam?ref=v1.0.0"
  name        = "casey-observability-sink"
  create_sink = true

  sink_policy_principals = [
    "arn:aws:organizations::999999999999:organization/o-abc1234567",
  ]
}
```
</details>

<details>
<summary><strong>5 · Widening the sink policy's shared data types (traces + Application Insights)</strong></summary>

```hcl
module "oam_sink" {
  source      = "git::https://github.com/microsoftexpert/tf_mod_aws_oam?ref=v1.0.0"
  name        = "casey-observability-sink"
  create_sink = true

  sink_policy_principals = ["111111111111"]

  # Secure-by-default opt-out: widen beyond the metrics+logs default.
  sink_policy_resource_types = [
    "AWS::CloudWatch::Metric",
    "AWS::Logs::LogGroup",
    "AWS::XRay::Trace",
    "AWS::ApplicationInsights::Application",
  ]
}
```
</details>

<details>
<summary><strong>6 · Source account linking metrics only</strong></summary>

```hcl
module "oam_source" {
  source      = "git::https://github.com/microsoftexpert/tf_mod_aws_oam?ref=v1.0.0"
  name        = "source-account-oam"
  create_sink = false

  links = {
    central = {
      sink_identifier = module.oam_sink.arn # only valid same-account/same-state; cross-account, paste the literal ARN
      resource_types  = ["AWS::CloudWatch::Metric"]
    }
  }
}
```
</details>

<details>
<summary><strong>7 · Source account linking metrics + log groups with a custom label</strong></summary>

```hcl
module "oam_source" {
  source      = "git::https://github.com/microsoftexpert/tf_mod_aws_oam?ref=v1.0.0"
  name        = "source-account-oam"
  create_sink = false

  links = {
    central = {
      sink_identifier = "arn:aws:oam:us-east-1:333333333333:sink/abc12345-1111-2222-3333-444455556666"
      resource_types  = ["AWS::CloudWatch::Metric", "AWS::Logs::LogGroup"]
      label_template  = "$AccountName ($AccountId)"
    }
  }
}
```
</details>

<details>
<summary><strong>8 · Source account with a log-group filter (only Lambda + AWSLogs groups)</strong></summary>

```hcl
module "oam_source" {
  source      = "git::https://github.com/microsoftexpert/tf_mod_aws_oam?ref=v1.0.0"
  name        = "source-account-oam"
  create_sink = false

  links = {
    central = {
      sink_identifier  = "arn:aws:oam:us-east-1:333333333333:sink/abc12345-1111-2222-3333-444455556666"
      resource_types   = ["AWS::Logs::LogGroup"]
      log_group_filter = "LogGroupName LIKE 'aws/lambda/%' OR LogGroupName LIKE 'AWSLogs%'"
    }
  }
}
```
</details>

<details>
<summary><strong>9 · Source account with a metric-namespace filter</strong></summary>

```hcl
module "oam_source" {
  source      = "git::https://github.com/microsoftexpert/tf_mod_aws_oam?ref=v1.0.0"
  name        = "source-account-oam"
  create_sink = false

  links = {
    central = {
      sink_identifier = "arn:aws:oam:us-east-1:333333333333:sink/abc12345-1111-2222-3333-444455556666"
      resource_types  = ["AWS::CloudWatch::Metric"]
      metric_filter   = "Namespace IN ('AWS/EC2', 'AWS/ELB', 'AWS/S3')"
    }
  }
}
```
</details>

<details>
<summary><strong>10 · `for_each` pattern — one source account linking to two different sinks</strong></summary>

```hcl
module "oam_source" {
  source      = "git::https://github.com/microsoftexpert/tf_mod_aws_oam?ref=v1.0.0"
  name        = "source-account-oam"
  create_sink = false

  links = {
    regional_sink = {
      sink_identifier = "arn:aws:oam:us-east-1:333333333333:sink/abc12345-1111-2222-3333-444455556666"
      resource_types  = ["AWS::CloudWatch::Metric", "AWS::Logs::LogGroup"]
    }
    security_sink = {
      sink_identifier = "arn:aws:oam:us-east-1:444444444444:sink/def67890-4444-5555-6666-777788889999"
      resource_types  = ["AWS::XRay::Trace"]
      label_template  = "$AccountName-security"
    }
  }
}
```
</details>

<details>
<summary><strong>11 · Tags example — merging with provider `default_tags`</strong></summary>

```hcl
# Root module provider:
provider "aws" {
  default_tags {
    tags = {
      CostCenter = "shared-services"
      ManagedBy  = "terraform"
    }
  }
}

module "oam_sink" {
  source      = "git::https://github.com/microsoftexpert/tf_mod_aws_oam?ref=v1.0.0"
  name        = "casey-observability-sink"
  create_sink = true

  sink_policy_principals = ["111111111111"]

  tags = {
    Environment = "shared-services" # resource tag wins over any conflicting default_tags key
    Team        = "cloud-infrastructure"
  }
}

# tags_all on the sink reflects: CostCenter, ManagedBy, Environment, Team
```
</details>

<details>
<summary><strong>12 · Secure-by-default opt-out — widen resource types AND authorize an org (both explicit)</strong></summary>

```hcl
module "oam_sink" {
  source      = "git::https://github.com/microsoftexpert/tf_mod_aws_oam?ref=v1.0.0"
  name        = "casey-observability-sink"
  create_sink = true

  # Opt-out #1: org-wide instead of a short account allow-list.
  sink_policy_principals = ["o-abc1234567"]

  # Opt-out #2: every supported data type, not just the metrics+logs default.
  sink_policy_resource_types = [
    "AWS::CloudWatch::Metric",
    "AWS::Logs::LogGroup",
    "AWS::XRay::Trace",
    "AWS::ApplicationInsights::Application",
    "AWS::InternetMonitor::Monitor",
  ]
}
```
</details>

<details>
<summary><strong>13 · `import` block — adopting an existing sink into this module</strong></summary>

```hcl
import {
  to = module.oam_sink.aws_oam_sink.this[0]
  id = "arn:aws:oam:us-east-1:333333333333:sink/abc12345-1111-2222-3333-444455556666"
}

module "oam_sink" {
  source      = "git::https://github.com/microsoftexpert/tf_mod_aws_oam?ref=v1.0.0"
  name        = "casey-observability-sink" # must match the existing sink's name
  create_sink = true
}
```
</details>

<details>
<summary><strong>14 · Self-monitoring account — both sink and links in one call</strong></summary>

```hcl
module "oam_self" {
  source      = "git::https://github.com/microsoftexpert/tf_mod_aws_oam?ref=v1.0.0"
  name        = "casey-self-monitoring-sink"
  create_sink = true

  sink_policy_principals = ["111111111111"] # a peer account this account ALSO monitors

  links = {
    central = {
      sink_identifier = "arn:aws:oam:us-east-1:999999999999:sink/parent-org-sink-id"
      resource_types  = ["AWS::CloudWatch::Metric"]
    }
  }
  # depends_on inside main.tf ensures aws_oam_sink_policy.this exists before
  # aws_oam_link.this is created, even though both are in this same apply.
}
```
</details>

<details>
<summary><strong>15 · End-to-end composition — log group in a source account shared to a monitoring sink</strong></summary>

```hcl
# --- Source account: the telemetry itself, via terraform-aws-cloudwatch-log-group ---
module "app_logs" {
  source            = "git::https://github.com/microsoftexpert/tf_mod_aws_cloudwatch_log_group?ref=v1.0.0"
  name              = "/casey/app/orders-service"
  retention_in_days = 90
  kms_key_arn       = module.log_kms.arn
}

# --- Source account: the OAM link sharing that account's log groups ---
module "oam_source" {
  source      = "git::https://github.com/microsoftexpert/tf_mod_aws_oam?ref=v1.0.0"
  name        = "orders-account-oam"
  create_sink = false

  links = {
    central = {
      sink_identifier  = "arn:aws:oam:us-east-1:333333333333:sink/abc12345-1111-2222-3333-444455556666"
      resource_types   = ["AWS::CloudWatch::Metric", "AWS::Logs::LogGroup"]
      log_group_filter = "LogGroupName LIKE '/casey/app/%'"
    }
  }

  tags = {
    Application = "orders-service"
  }
}

# --- Monitoring account (separate state/pipeline run): the sink authorizing it ---
module "oam_monitoring" {
  source      = "git::https://github.com/microsoftexpert/tf_mod_aws_oam?ref=v1.0.0"
  name        = "casey-central-observability-sink"
  create_sink = true

  sink_policy_principals     = ["111111111111"] # the orders account above
  sink_policy_resource_types = ["AWS::CloudWatch::Metric", "AWS::Logs::LogGroup"]

  tags = {
    Environment = "shared-services"
  }
}
```
</details>

---

## 📥 Inputs (high-level)

**Core**
- `name` — sink name (monitoring-account side); FORCE-NEW in practice (see Architecture Notes)
- `create_sink` — `true` (monitoring account) / `false` (source account)

**Sink policy (monitoring-account side)**
- `sink_policy_principals` — account ids / Organization ids/ARNs authorized to link; empty = default-deny
- `sink_policy_resource_types` — data types those principals may request; defaults to metrics + log groups

**Links (source-account side)**
- `links` — map keyed by caller string; each entry: `sink_identifier`, `resource_types`, `label_template`, `log_group_filter`, `metric_filter`

**Universal tail**
- `tags` — merged into `tags_all`, applied to the sink and every link
- `timeouts` — `create` / `update` / `delete`

---

## 🧾 Outputs

- `id` — sink id (= its ARN) when `create_sink = true`; `null` otherwise
- `arn` — sink ARN when `create_sink = true`; `null` otherwise — the primary cross-account reference
- `sink_id` — AWS-generated id embedded in the sink ARN; `null` when no sink
- `name` — sink name; `null` when no sink
- `sink_policy_arn` — ARN the policy is attached to; `null` until a principal is authorized
- `links` — map (keyed as `var.links`) of each link's `id` / `arn` / `label` / `link_id` / `sink_arn` / `tags_all`
- `tags_all` — merged tags on the sink incl. provider `default_tags`; `null` when no sink

No output in this module is `sensitive = true` — OAM resources carry no secret values.

---

## 🧱 Design Principles

- **Default-deny sink policy.** No `aws_oam_sink_policy` is created at all until `sink_policy_principals` is populated — opt-out by simply populating the list; there is no insecure default to disable.
- **Never a wildcard principal.** The module has no code path that emits an unconditional `Principal = "*"` — organization-wide sharing requires an explicit `aws:PrincipalOrgID` condition derived from a real Organization id/ARN.
- **Least data-type sharing.** `sink_policy_resource_types` defaults to metrics + log groups only. Opt out by listing the additional types (`AWS::XRay::Trace`, `AWS::ApplicationInsights::Application`, `AWS::InternetMonitor::Monitor`) explicitly — see Example 12.
- **Explicit account/org scoping over convenience.** Accepting a single friendly `sink_policy_principals` list (rather than separate "accounts" and "orgs" variables) does not relax scoping — the module still renders account-id and org-id statements separately, each fully scoped.

---

## 🚀 Runbook

```powershell
cd C:\GitHubCode\newawsmodules\terraform-aws-oam
terraform init -backend=false
terraform validate
terraform fmt -check
```

> ⚠️ `terraform plan` / `terraform apply` require valid AWS credentials (profile / SSO / OIDC) and a Region, resolved entirely through the caller's provider configuration. Always pin the module source with `?ref=v1.0.0` — never a branch — so a monitoring-account and source-account pipeline can't silently drift onto different module versions.

---

## 🧪 Testing

- `terraform validate` and `terraform fmt -check` pass with `-backend=false` (no cloud credentials required).
- Recommended live smoke test in a non-production account pair: apply the monitoring-account sink with `sink_policy_principals` set to a sandbox account id, then apply the source-account `links` entry pointing at that sink's `arn`, and confirm the link reaches `label`/`link_id` outputs (indicating the AWS API accepted `CreateLink`) rather than an `AccessDenied` error.
- `checkov`/`tflint` per the shared `validate_all_modules.ps1` harness — no AWS-specific custom rule exists yet for OAM; standard IAM-wildcard and tagging checks apply.

---

## 💬 Example Output

```
$ terraform apply # monitoring account

Changes to Outputs:
 + arn = "arn:aws:oam:us-east-1:333333333333:sink/abc12345-1111-2222-3333-444455556666"
 + id = "arn:aws:oam:us-east-1:333333333333:sink/abc12345-1111-2222-3333-444455556666"
 + sink_id = "abc12345-1111-2222-3333-444455556666"
 + sink_policy_arn = "arn:aws:oam:us-east-1:333333333333:sink/abc12345-1111-2222-3333-444455556666"
 + tags_all = {
 "Environment" = "shared-services"
 }

$ terraform apply # source account, after wiring links[*].sink_identifier

Changes to Outputs:
 + links = {
 + central = {
 + arn = "arn:aws:oam:us-east-1:111111111111:link/11112222-3333-4444-5555-666677778888"
 + id = "arn:aws:oam:us-east-1:111111111111:link/11112222-3333-4444-5555-666677778888"
 + label = "orders-account"
 + link_id = "11112222-3333-4444-5555-666677778888"
 + sink_arn = "arn:aws:oam:us-east-1:333333333333:sink/abc12345-1111-2222-3333-444455556666"
 + tags_all = {
 "Application" = "orders-service"
 }
 }
 }
```

---

## 🔍 Troubleshooting

- **`CreateLink` fails with `AccessDeniedException`.** The sink policy in the monitoring account has not authorized this account/org yet — confirm `sink_policy_principals` includes this account's 12-digit id (or its org's id/ARN) and that `sink_policy_resource_types` includes every type this link requests.
- **`CreateLink` fails intermittently right after the sink policy was just applied.** This is the race AWS's own `aws_oam_link` documentation warns about — confirm the two applies ran in the right order (monitoring account, then source account); within a single apply, this module's `depends_on` on `aws_oam_sink_policy.this` already closes the race.
- **Tag drift on `tags_all`.** Usually a `default_tags` / resource-`tags` key collision — resource tags win; avoid duplicating the same key in both the provider `default_tags` block and this module's `tags` input.
- **Credential-chain failures during `plan`/`apply`.** Confirm `AWS_PROFILE` / SSO session / OIDC role resolves in the account you intend (monitoring vs. source) — a valid credential in the *wrong* account will plan cleanly against resources that don't exist where you expect.
- **Region mismatch.** Sinks and links are Region-scoped; a source account's provider Region must match the Region the sink you're linking to actually lives in, or `CreateLink` will not find the sink ARN.
- **IAM permission denials.** Cross-check the failing action against the `## Required IAM Permissions` table above — remember the two sides (`oam:PutSinkPolicy` vs. `oam:CreateLink`) belong to two different principals in two different accounts; granting one does not grant the other.
- **Destroying a sink that still has active links.** Deleting a sink out from under active links leaves those links orphaned/broken on the source-account side. Destroy or repoint every `aws_oam_link` first, then the sink.

---

## 🔗 Related Docs

- Terraform Registry: `aws_oam_sink` resource reference
- Terraform Registry: `aws_oam_link` resource reference
- Terraform Registry: `aws_oam_sink_policy` resource reference
- AWS documentation: CloudWatch Observability Access Manager — setting up cross-account observability
- AWS documentation: CloudWatch unified cross-account observability concepts and IAM actions
- AWS CLI reference: `aws oam update-link`

---

> 🧡 *"Infrastructure as Code should be standardized, consistent, and secure."*
