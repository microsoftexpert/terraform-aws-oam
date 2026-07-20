# terraform-aws-oam — SCOPE

Composite module for AWS CloudWatch **Observability Access Manager (OAM)** —
the cross-account/cross-Region primitive that lets a central **monitoring
account** view CloudWatch metrics, Logs log groups, X-Ray traces, and
Application Signals/Insights data that live in other **source accounts**,
without copying the data. This module owns the sink (monitoring-account side),
the sink's resource policy (who may link to it), and the links (source-account
side). It does **not** own the underlying telemetry (log groups, metrics,
traces) — those are managed by the resource that produces them, in the source
account, by an entirely different module.

- **Module type:** Composite
- **Primary resource (keystone):** `aws_oam_sink.this` (0-or-1, `count`-gated —
  see "Design decisions" for why an optional keystone toggle is the correct
  idiom here rather than a `for_each` collection)

## In-scope resources

The module manages **all** of the following (allow-list):

- `aws_oam_sink` — keystone; the monitoring-account endpoint that accepts links
- `aws_oam_sink_policy` — resource policy on the sink; the sole gate that
  authorizes which source accounts/orgs may create a link against it
- `aws_oam_link` — one per source account per sink, `for_each`-keyed; declares
  what data types that source account shares and how they are labeled/filtered

## Out-of-scope resources (consumed by reference)

Referenced by ARN or left entirely to the resource's own owning module — never
created here:

- The actual telemetry being shared — CloudWatch log groups
  (`terraform-aws-cloudwatch-log-group`), custom/default metrics (emitted by any
  compute/database/networking module), X-Ray traces, and Application
  Signals/Insights applications. OAM shares **visibility** into these; it does
  not create or configure them.
- The monitoring-account sink, when this invocation is a source-account-only
  call (`create_sink = false`) — referenced by its `arn` (`sink_identifier`
  input), created by a separate invocation of this same module in the
  monitoring account.
- IAM/Organizations principals named in `sink_policy_principals` — referenced
  by account id / Organization id only, never created or assumed here.
- Cross-account read access for viewing the shared data in the CloudWatch
  console/API (the "monitoring account can now query source-account metrics")
  is an OAM **behavior**, not a separate resource — it activates automatically
  once a link is ACTIVE.

## Consumes

| Input | Type | Source module |
|---|---|---|
| `sink_policy_principals[*]` | `string` (12-digit account id, or Organization id/ARN) | Account/Organization inventory — not a Terraform module; typically a pipeline variable or `data.aws_organizations_organization` |
| `links[*].sink_identifier` | `string` (sink ARN) | Another invocation of `terraform-aws-oam` (`create_sink = true`) in the monitoring account — passed as a literal ARN string across the account boundary |

> **Foundation-adjacent module** — OAM consumes no infrastructure resource by
> reference (no `vpc_id`, no `kms_key_arn`); its only cross-boundary input is
> the sink ARN, which crosses an **account** boundary rather than a
> intra-account module dependency.

## Required IAM permissions

Split by **which side of the pattern this invocation manages** — the two sides
almost always run as separate pipeline executions against separate AWS
accounts, so the two permission sets are typically held by two different CI/CD
roles.

**Monitoring-account side (`create_sink = true`):**

| Action | Required for |
|---|---|
| `oam:CreateSink`, `oam:GetSink`, `oam:DeleteSink`, `oam:ListSinks` | Sink lifecycle |
| `oam:PutSinkPolicy`, `oam:GetSinkPolicy`, `oam:DeleteSinkPolicy` | Sink policy management |
| `oam:TagResource`, `oam:UntagResource`, `oam:ListTagsForResource` | Tagging the sink |

**Source/member-account side (`create_sink = false`, or `links` populated in a
self-monitoring account):**

| Action | Required for |
|---|---|
| `oam:CreateLink`, `oam:GetLink`, `oam:UpdateLink`, `oam:DeleteLink`, `oam:ListAttachedLinks` | Link lifecycle |
| `oam:TagResource`, `oam:UntagResource`, `oam:ListTagsForResource` | Tagging the link |

No `iam:PassRole` is required by either side — OAM does not assume an
execution role on the caller's behalf; source-account visibility is granted
purely through the sink's resource policy plus the link. **No service-linked
role** is created or required.

> ⚠️ **Dual-account nature.** `oam:CreateLink` in the source account will fail
> with `AccessDeniedException` until the sink's resource policy (managed by the
> monitoring-account principal via `oam:PutSinkPolicy`) explicitly authorizes
> that source account/org — the two permission sets above must both be
> satisfied, by two different principals, for a link to reach ACTIVE.

## AWS Prerequisites

- **No service-linked role** is required for OAM.
- **No account-level opt-in** is required — OAM is available by default in
  every commercial-partition account/Region where the service is offered.
- **This is inherently a multi-account pattern.** The sink lives in the
  central monitoring/observability account; links are created **from** each
  source/member account, each pointing **at** the sink's ARN. A single
  Terraform apply almost never manages both sides at once (the exception is a
  self-monitoring account, see "Design decisions"). Plan your pipeline so the
  monitoring account's sink (and its policy) is applied **before** any source
  account attempts to create a link — the provider's own documentation notes
  link creation can fail if the sink policy is not yet in place, which is why
  this module wires an explicit `depends_on`.
- **`resource_types` enum** — the data types a sink/link can share. Valid
  values confirmed against the `hashicorp/aws` v6.54.0 schema and the AWS OAM
  API: `AWS::CloudWatch::Metric`, `AWS::Logs::LogGroup`, `AWS::XRay::Trace`,
  `AWS::ApplicationInsights::Application`, `AWS::InternetMonitor::Monitor`.
- **Region-scoped.** A sink and its links are Region-specific resources — a
  source account sharing telemetry from three Regions needs a link (and, if
  those Regions have separate sinks, a sink) per Region. No `region` module
  variable is declared; each Region is a separate `providers = {}` /
  root-module invocation per the standard Casey's Region model.
- **Quotas:** default service quotas (verify current values via Service
  Quotas before a large rollout) apply per account — number of sinks per
  account, number of links per sink, and number of links per source account.
  None are unusually low for typical Casey's account topologies, but a
  many-hundred-account Organization-wide rollout should check current limits
  before applying broadly.

## Emits

| Output | Description | Consumed by |
|---|---|---|
| `id` / `arn` | Sink id/ARN (`create_sink = true` only; `null` otherwise) | Source-account `links[*].sink_identifier` inputs — the primary cross-account reference |
| `sink_id` | AWS-generated id embedded in the sink ARN | Diagnostics, console deep-links |
| `sink_policy_arn` | ARN the sink policy is attached to (`null` until a principal is authorized) | Confirms the default-deny gate has been lifted |
| `links` | Map (keyed as `var.links`) of each link's `id`/`arn`/`label`/`link_id`/`sink_arn`/`tags_all` | Downstream wiring checks; audit/governance |
| `tags_all` | All tags on the sink incl. provider `default_tags` (`create_sink = true` only) | governance/audit |

## Provider gotchas

- **The sink policy is default-deny.** A fresh `aws_oam_sink` accepts **zero**
  links until `aws_oam_sink_policy` explicitly authorizes a principal — this
  module renders no policy at all (rather than a permissive placeholder) until
  `sink_policy_principals` is populated, so "sink exists but nothing can link
  to it yet" is the expected, secure starting state.
- **Explicitly authorize which account IDs/orgs may link — never `"*"`.** The
  sink policy's `Principal` is always scoped to the account ids
  (`arn:aws:iam::<acct>:root`) or the `aws:PrincipalOrgID` condition derived
  from `sink_policy_principals`; the module never renders a wildcard
  principal.
- **`oam:ResourceTypes` condition scopes the *grant*, not just the *link*.**
  `sink_policy_resource_types` bounds what any authorized principal is
  *permitted* to request; `links[*].resource_types` is what a given source
  account actually *requests* — the latter must be a subset of the former or
  `CreateLink`/`UpdateLink` is rejected with `AccessDenied`. Keep both lists as
  narrow as the observability use case actually requires (least data-type
  sharing).
- **`resource_types` is mutable, not force-new — contrary to a common
  assumption about AWS OAM links.** The AWS API exposes `UpdateLink`
  (confirmed via `aws oam update-link --resource-types ...` in AWS
  documentation and via the sink-policy example's `oam:UpdateLink` action),
  and the `hashicorp/aws` v6.54.0 `aws_oam_link` resource schema carries no
  `ForceNew` annotation on `resource_types`. Changing the resource types an
  existing link shares is therefore an in-place update, not a
  destroy/recreate. (If you have observed different behavior in a specific
  provider version, treat that as a provider regression to report, not the
  documented default.)
- **`name` on the sink is effectively immutable in practice.** The schema does
  not mark it `ForceNew`, but AWS OAM sinks are typically named once and
  referenced by ARN everywhere downstream — renaming triggers a recreation of
  the ARN identity that every source-account link points at, so treat a
  rename as a coordinated, multi-account operation, not a routine edit.
- **Race on first apply.** AWS's own documentation warns that creating an
  `aws_oam_link` can fail if the target sink's `aws_oam_sink_policy` is not
  yet created — this module adds an explicit `depends_on` from
  `aws_oam_link.this` to `aws_oam_sink_policy.this` to close that race for the
  (uncommon) case where both are managed in the same apply; for the normal
  cross-account case, sequence your pipeline so the monitoring-account apply
  completes first.
- **`tags` vs `tags_all`.** `var.tags` flows to the sink and to every link;
  `aws_oam_sink_policy` is not taggable. `tags_all` on the sink merges over
  provider `default_tags` (resource tags win on key conflict); each link's
  `tags_all` is exposed per-entry inside the `links` output map.
- **`arn` is the cross-resource/cross-account reference type** — always pass
  the sink's `arn` output (never `id`, even though for OAM sinks `id` and
  `arn` are numerically identical) as `links[*].sink_identifier` so the intent
  reads correctly at the call site.

## Secure-by-default decisions

| Posture | Default | Opt-out |
|---|---|---|
| Sink policy existence | **no policy created** (default-deny) until `sink_policy_principals` is non-empty | populate `sink_policy_principals` |
| Sink policy principal shape | explicit account ids / `aws:PrincipalOrgID` condition — never `"*"` unconditional | not offered — the module has no wildcard-principal code path |
| Data types shared | `sink_policy_resource_types` defaults to metrics + log groups only, not every supported type | widen the list explicitly per sink |
| Cross-account acceptance | explicit, least-privilege grant per account/org — no blanket organization-wide access unless you supply an org id/ARN | supply an org id/ARN deliberately when org-wide sharing is genuinely intended |

## Design decisions

- One composite owns the sink, its policy, and every link so a complete,
  least-privilege cross-account observability relationship — "who may share
  what to whom" — is described from either side of the account boundary using
  the same module, rather than hand-rolling `aws_oam_sink_policy` JSON at every
  call site.
- **`count`, not `for_each`, gates the sink.** `aws_oam_sink.this` is a single
  optional keystone toggle (`create_sink`) selecting which side of the pattern
  this invocation plays, not a repeating child collection — `for_each` is
  reserved for `links`, which genuinely is a keyed collection (one entry per
  source account/purpose). This mirrors the ASG-launch-template and
  cost-management precedents elsewhere in the library where a single optional
  primary resource is `count`-gated rather than modeled as a one-entry map.
- **No `configuration_aliases` / cross-account provider wiring**, unlike
  `terraform-aws-vpc-peering`. Every OAM resource (sink, sink policy, link) is
  created in a single account/Region and the three resource types reference
  each other purely by ARN string — there is no Terraform-native requester/
  accepter resource pair to reconcile within one provider graph, so the
  simpler pattern (call the module once per account, pass the sink ARN as a
  plain string) is both correct and enough.
- Underlying telemetry (log groups, metrics, traces, Application Signals) is
  deliberately out of scope — those resources have independent lifecycles
  owned by the modules that create them; OAM only grants **visibility**
  across the account boundary.
