###############################################################################
# Primary outputs (id + arn) — sink, monitoring-account side
#
# All sink outputs are try(...,null): a source-account-only invocation
# (create_sink = false) creates no aws_oam_sink, so these resolve to null there.
###############################################################################

output "id" {
 description = "ID of the sink (equal to its arn) when create_sink = true; null otherwise."
 value = try(aws_oam_sink.this[0].id, null)
}

output "arn" {
 description = "ARN of the sink when create_sink = true; null otherwise. This is the value source accounts pass as links[*].sink_identifier to link to this sink — the primary cross-account/cross-module reference emitted by this module."
 value = try(aws_oam_sink.this[0].arn, null)
}

output "sink_id" {
 description = "AWS-generated id string embedded in the sink ARN, when create_sink = true; null otherwise."
 value = try(aws_oam_sink.this[0].sink_id, null)
}

output "name" {
 description = "Name of the sink when create_sink = true; null otherwise."
 value = try(aws_oam_sink.this[0].name, null)
}

###############################################################################
# Sink policy (monitoring-account side)
###############################################################################

output "sink_policy_arn" {
 description = "ARN of the sink the policy is attached to, when a sink policy was created (create_sink = true and sink_policy_principals is non-empty); null otherwise (default-deny — no source account is authorized yet)."
 value = try(aws_oam_sink_policy.this[0].arn, null)
}

###############################################################################
# Links (source-account side) — map keyed as var.links
###############################################################################

output "links" {
 description = <<EOT
Map (keyed as var.links) of the created aws_oam_link resources:
 id - ARN of the link (equal to arn)
 arn - ARN of the link
 label - Label assigned to this link, rendered from label_template
 link_id - AWS-generated id string embedded in the link ARN
 sink_arn - ARN of the sink this link points to
 tags_all - All tags on the link, including provider default_tags
EOT
 value = {
 for k, l in aws_oam_link.this: k => {
 id = l.id
 arn = l.arn
 label = l.label
 link_id = l.link_id
 sink_arn = l.sink_arn
 tags_all = l.tags_all
 }
 }
}

###############################################################################
# Tags
###############################################################################

output "tags_all" {
 description = "All tags on the sink, including those inherited from provider default_tags (resource tags win on key conflict), when create_sink = true; null otherwise. See the `links[*].tags_all` map for per-link tags in a source-account-only invocation."
 value = try(aws_oam_sink.this[0].tags_all, null)
}
