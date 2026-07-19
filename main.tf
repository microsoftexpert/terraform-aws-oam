###############################################################################
# Local derivations
#
# sink_policy_principals accepts a single friendly list mixing AWS account ids
# and AWS Organization ids/ARNs. It is split here into two buckets so the
# generated policy can render the correct principal shape for each: individual
# account ids become an explicit Principal.AWS list; org ids/ARNs become a
# Principal = "*" statement scoped down by an aws:PrincipalOrgID condition
# (the standard least-privilege pattern for org-wide resource-policy grants).
###############################################################################

locals {
 sink_policy_account_ids = [
 for p in var.sink_policy_principals: p
 if can(regex("^[0-9]{12}$", p))
 ]

 sink_policy_org_ids = distinct(concat([for p in var.sink_policy_principals: p if can(regex("^o-[a-z0-9]{10,32}$", p))],
 [
 for p in var.sink_policy_principals:
 regex("organization/(o-[a-z0-9]{10,32})", p)[0]
 if can(regex("^arn:aws:organizations::[0-9]{12}:organization/o-[a-z0-9]{10,32}$", p))
 ],))

 sink_policy_statements = concat(length(local.sink_policy_account_ids) > 0 ? [{
 Sid = "AllowAccountLinking"
 Effect = "Allow"
 Principal = {
 AWS = [for a in local.sink_policy_account_ids: "arn:aws:iam::${a}:root"]
 }
 Action = ["oam:CreateLink", "oam:UpdateLink"]
 Resource = "*"
 Condition = {
 "ForAllValues:StringEquals" = {
 "oam:ResourceTypes" = var.sink_policy_resource_types
 }
 }
 }]: [],
 length(local.sink_policy_org_ids) > 0 ? [{
 Sid = "AllowOrgLinking"
 Effect = "Allow"
 Principal = "*"
 Action = ["oam:CreateLink", "oam:UpdateLink"]
 Resource = "*"
 Condition = {
 "ForAllValues:StringEquals" = {
 "oam:ResourceTypes" = var.sink_policy_resource_types
 }
 "StringEquals" = {
 "aws:PrincipalOrgID" = local.sink_policy_org_ids
 }
 }
 }]: [],)

 sink_policy_json = jsonencode({
 Version = "2012-10-17"
 Statement = local.sink_policy_statements
 })
}

###############################################################################
# Sink (keystone — monitoring-account side)
#
# Guarded via count (0-or-1), not for_each: this is a single optional keystone
# toggle (create_sink), not a repeating child collection, so count is the
# correct idiom here — for_each is reserved for
# the `links` child collection below. name is FORCE-NEW (see variables.tf).
###############################################################################

resource "aws_oam_sink" "this" {
 count = var.create_sink ? 1: 0

 name = var.name
 tags = var.tags

 dynamic "timeouts" {
 for_each = (var.timeouts.create != null || var.timeouts.update != null || var.timeouts.delete != null) ? [var.timeouts]: []
 content {
 create = timeouts.value.create
 update = timeouts.value.update
 delete = timeouts.value.delete
 }
 }
}

###############################################################################
# Sink policy (monitoring-account side)
#
# Guarded via count: materializes only when a sink exists AND at least one
# principal has been authorized. This is the secure-by-default gate — without an
# explicit sink_policy_principals entry, the sink accepts zero links (default
# deny), matching the "AWS Prerequisites" note in SCOPE.md that a fresh sink is
# unusable until a policy grants access.
###############################################################################

resource "aws_oam_sink_policy" "this" {
 count = var.create_sink && length(var.sink_policy_principals) > 0 ? 1: 0

 sink_identifier = aws_oam_sink.this[0].arn
 policy = local.sink_policy_json

 dynamic "timeouts" {
 for_each = (var.timeouts.create != null || var.timeouts.update != null || var.timeouts.delete != null) ? [var.timeouts]: []
 content {
 create = timeouts.value.create
 update = timeouts.value.update
 delete = timeouts.value.delete
 }
 }
}

###############################################################################
# Links (source-account side)
#
# Child collection via for_each over map(object(...)) keyed by the caller's
# stable string, per the modern community pattern (no count for repeating
# collections). depends_on guards against the documented provider race — the
# sink's policy (when managed in this same call, e.g. a self-monitoring account)
# must exist before a link is attempted, or CreateLink can fail even though the
# API call retries; declaring the dependency explicitly avoids that race
# entirely. For the common cross-account case the sink policy is NOT managed by
# this invocation, so this dependency is an empty no-op — order is guaranteed
# instead by applying the monitoring-account module first.
###############################################################################

resource "aws_oam_link" "this" {
 for_each = var.links

 label_template = each.value.label_template
 resource_types = each.value.resource_types
 sink_identifier = each.value.sink_identifier
 tags = var.tags

 dynamic "link_configuration" {
 for_each = (each.value.log_group_filter != null || each.value.metric_filter != null) ? [1]: []
 content {
 dynamic "log_group_configuration" {
 for_each = each.value.log_group_filter != null ? [each.value.log_group_filter]: []
 content {
 filter = log_group_configuration.value
 }
 }

 dynamic "metric_configuration" {
 for_each = each.value.metric_filter != null ? [each.value.metric_filter]: []
 content {
 filter = metric_configuration.value
 }
 }
 }
 }

 dynamic "timeouts" {
 for_each = (var.timeouts.create != null || var.timeouts.update != null || var.timeouts.delete != null) ? [var.timeouts]: []
 content {
 create = timeouts.value.create
 update = timeouts.value.update
 delete = timeouts.value.delete
 }
 }

 depends_on = [aws_oam_sink_policy.this]
}
