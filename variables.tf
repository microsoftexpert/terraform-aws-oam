###############################################################################
# Identity
###############################################################################

variable "name" {
 description = <<EOT
Name for the CloudWatch Observability Access Manager sink created by this module
when create_sink = true (the MONITORING account). REQUIRED regardless of
create_sink, but only consumed by the sink itself — a source-account-only
invocation (create_sink = false) accepts it for call-site clarity/documentation
only and does not use it on any resource. FORCE-NEW: changing the name of an
existing sink destroys and recreates it (a new ARN), invalidating every
aws_oam_link in every source account that currently points at it — coordinate a
rename with every source account before applying.
EOT
 type = string
}

###############################################################################
# Required arguments — which side of the pattern this invocation manages
###############################################################################

variable "create_sink" {
 description = <<EOT
Whether this module invocation creates the aws_oam_sink keystone (true) or is a
SOURCE-ACCOUNT-ONLY invocation that creates only aws_oam_link resources pointing
at a sink managed elsewhere (false). Set true exactly once, in the central
monitoring/observability account. Set false in every source/member account. A
single account may set this true AND populate `links` if it monitors itself
alongside sharing to a higher-tier sink (self-link).
EOT
 type = bool
 default = true
}

###############################################################################
# Optional config — sink policy (monitoring-account side)
###############################################################################

variable "sink_policy_principals" {
 description = <<EOT
Source-account identifiers authorized to create an aws_oam_link against the sink
this module creates. REQUIRED (non-empty) for any source account to be able to
link — this module is secure-by-default: no aws_oam_sink_policy is created at
all (default-deny) until this list is populated. Ignored when create_sink =
false.

Each entry is one of:
 - a 12-digit AWS account id -> authorizes
 that single account (rendered as an arn:aws:iam::<acct>:root principal)
 - an AWS Organization id ("o-xxxxxxxxxx") or an Organizations ARN
 ("arn:aws:organizations::<mgmt-acct-id>:organization/o-xxxxxxxxxx")
 -> authorizes
 every account in that org via an aws:PrincipalOrgID condition
EOT
 type = list(string)
 default = []

 validation {
 condition = alltrue([
 for p in var.sink_policy_principals:
 can(regex("^[0-9]{12}$", p)) ||
 can(regex("^o-[a-z0-9]{10,32}$", p)) ||
 can(regex("^arn:aws:organizations::[0-9]{12}:organization/o-[a-z0-9]{10,32}$", p))
 ])
 error_message = "Each sink_policy_principals entry must be a 12-digit AWS account id, an AWS Organization id (o-xxxxxxxxxx), or an Organizations ARN (arn:aws:organizations::<mgmt-acct-id>:organization/o-xxxxxxxxxx)."
 }
}

variable "sink_policy_resource_types" {
 description = <<EOT
Data types that authorized source accounts/orgs (sink_policy_principals) are
permitted to share to this sink, enforced via an oam:ResourceTypes condition on
the generated sink policy. Defaults to metrics + log groups only — the
least-privilege pair most cross-account observability setups actually need —
rather than opting every source account into every supported data type. Valid
values: AWS::CloudWatch::Metric, AWS::Logs::LogGroup, AWS::XRay::Trace,
AWS::ApplicationInsights::Application, AWS::InternetMonitor::Monitor. Ignored
when create_sink = false or sink_policy_principals is empty (no policy is
created in that case).
EOT
 type = list(string)
 default = ["AWS::CloudWatch::Metric", "AWS::Logs::LogGroup"]

 validation {
 condition = alltrue([
 for rt in var.sink_policy_resource_types:
 contains([
 "AWS::CloudWatch::Metric",
 "AWS::Logs::LogGroup",
 "AWS::XRay::Trace",
 "AWS::ApplicationInsights::Application",
 "AWS::InternetMonitor::Monitor",
 ], rt)
 ])
 error_message = "sink_policy_resource_types entries must each be one of: AWS::CloudWatch::Metric, AWS::Logs::LogGroup, AWS::XRay::Trace, AWS::ApplicationInsights::Application, AWS::InternetMonitor::Monitor."
 }
}

###############################################################################
# Optional config — links (source-account side)
###############################################################################

variable "links" {
 description = <<EOT
Map of aws_oam_link resources to create FROM this (source/member) account TO a
monitoring-account sink, keyed by a caller-supplied stable string. Populate this
when create_sink = false (or, for a self-monitoring account, alongside create_sink
= true). Each entry:

 - sink_identifier: (Required) ARN of the monitoring-account sink to link to,
 of the form arn:aws:oam:<region>:<account-id>:sink/<sink-id>. Wire from
 the monitoring-account module's `arn` output — cross-account, so pass the
 literal ARN string (see providers.tf wiring notes); this module has no
 cross-account provider aliasing of its own.
 - resource_types: (Required) Data types THIS source account shares to the
 sink. Must be a subset of what the sink's policy allows
 (sink_policy_resource_types on the monitoring-account side) or link
 creation is rejected with AccessDenied. Valid values:
 AWS::CloudWatch::Metric, AWS::Logs::LogGroup, AWS::XRay::Trace,
 AWS::ApplicationInsights::Application, AWS::InternetMonitor::Monitor.
 Mutable in place via the OAM UpdateLink API — NOT force-new.
 - label_template: (Optional) Human-readable label template identifying this
 source account when viewed from the monitoring account. Defaults to
 "$AccountName". Supports the $AccountName / $AccountEmail / $AccountId
 macros, literal text, or a combination (e.g. "$AccountName-prod").
 - log_group_filter: (Optional) Filter string restricting which log groups are
 shared (meaningful only when resource_types includes
 AWS::Logs::LogGroup). Null (default) shares all log groups.
 - metric_filter: (Optional) Filter string restricting which metric
 namespaces are shared (meaningful only when resource_types includes
 AWS::CloudWatch::Metric). Null (default) shares all namespaces.
EOT
 type = map(object({
 sink_identifier = string
 resource_types = list(string)
 label_template = optional(string, "$AccountName")
 log_group_filter = optional(string)
 metric_filter = optional(string)
 }))
 default = {}

 validation {
 condition = alltrue(flatten([
 for k, l in var.links: [
 for rt in l.resource_types:
 contains([
 "AWS::CloudWatch::Metric",
 "AWS::Logs::LogGroup",
 "AWS::XRay::Trace",
 "AWS::ApplicationInsights::Application",
 "AWS::InternetMonitor::Monitor",
 ], rt)
 ]
 ]))
 error_message = "links[*].resource_types entries must each be one of: AWS::CloudWatch::Metric, AWS::Logs::LogGroup, AWS::XRay::Trace, AWS::ApplicationInsights::Application, AWS::InternetMonitor::Monitor."
 }

 validation {
 condition = alltrue([
 for k, l in var.links:
 can(regex("^arn:aws[a-zA-Z-]*:oam:[a-z0-9-]+:[0-9]{12}:sink/", l.sink_identifier))
 ])
 error_message = "links[*].sink_identifier must be an OAM sink ARN of the form arn:aws:oam:<region>:<account-id>:sink/<sink-id>."
 }
}

###############################################################################
# Universal tail
###############################################################################

variable "tags" {
 description = <<EOT
A map of tags to assign to all taggable resources created by this module (the
sink, when create_sink = true, and every link in `links`). These merge with
provider-level default_tags; resource tags win on key conflict. The computed
tags_all output reflects the merged set. The sink policy resource is not
taggable.
EOT
 type = map(string)
 default = {}
}

variable "timeouts" {
 description = <<EOT
Optional Terraform operation timeouts, applied to the sink, sink policy, and
every link this module manages. All three resources default to 1m
create/update/delete in the provider; raise this only if you observe timeouts in
practice (e.g. { create = "5m" }).
EOT
 type = object({
 create = optional(string)
 update = optional(string)
 delete = optional(string)
 })
 default = {}
}
