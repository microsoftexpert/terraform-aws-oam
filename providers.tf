terraform {
 required_version = ">= 1.12.0"

 required_providers {
 aws = {
 source = "hashicorp/aws"
 version = ">= 6.0, < 7.0"
 }
 }
}

###############################################################################
# Provider wiring (read before use)
#
# This module never declares a `provider "aws" {}` block and never handles
# credentials — the caller's provider configuration (region, credentials,
# default_tags, assume_role) is inherited entirely.
#
# CloudWatch Observability Access Manager is inherently a MULTI-ACCOUNT pattern,
# but every aws_oam_sink / aws_oam_link / aws_oam_sink_policy resource lives in a
# SINGLE account/Region and the three resource types reference each other only by
# ARN — unlike terraform-aws-vpc-peering, this module needs no `aws.peer`
# configuration_aliases. Call it once per account, in that account's own root
# module/pipeline run, each pointed at its own provider:
#
# * MONITORING account — call with create_sink = true and
# sink_policy_principals populated with every source account id / AWS
# Organization id allowed to link. Emits `arn` (the sink ARN) for source
# accounts to consume.
#
# module "oam_monitoring" {
# source = "git::https://github.com/microsoftexpert/tf_mod_aws_oam?ref=v1.0.0"
# name = "casey-central-observability-sink"
# create_sink = true
# sink_policy_principals = ["111111111111", "222222222222"]
# }
#
# * SOURCE / MEMBER account — call with create_sink = false and populate
# `links`, with sink_identifier set to the MONITORING account's sink `arn`
# output value passed in as a literal ARN string (cross-account wiring —
# e.g. via a pipeline variable, SSM Parameter, or remote-state data source
# with the appropriate cross-account read permission — never a direct
# Terraform module reference, since the two calls run against different
# AWS accounts/providers):
#
# module "oam_source" {
# source = "git::https://github.com/microsoftexpert/tf_mod_aws_oam?ref=v1.0.0"
# name = "casey-source-account-oam"
# create_sink = false
# links = {
# central = {
# sink_identifier = "arn:aws:oam:us-east-1:333333333333:sink/abc12345-1111-2222-3333-444455556666"
# resource_types = ["AWS::CloudWatch::Metric", "AWS::Logs::LogGroup"]
# }
# }
# }
#
# * A single account acting as BOTH monitoring and source (self-links) may set
# create_sink = true and also populate `links` in the same call — the
# depends_on wiring in main.tf ensures the sink policy exists before the
# link is created in that same-account case.
###############################################################################
