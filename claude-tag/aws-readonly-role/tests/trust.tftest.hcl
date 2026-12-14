mock_provider "aws" {
  mock_data "aws_caller_identity" { defaults = { account_id = "123456789012" } }
  mock_data "aws_region" { defaults = { region = "us-east-1" } }
  mock_resource "aws_iam_openid_connect_provider" { defaults = { arn = "arn:aws:iam::123456789012:oidc-provider/identity.anthropic.com/agents" } }
  mock_data "aws_iam_policy_document" { defaults = { json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}" } }
  override_during = plan
}

variables {
  subject_prefix     = "wimse://identity.anthropic.com/org/org_01TEST/agent/"
  log_group_prefixes = ["/aws/ecs/checkout"]
}

run "prefix_trust" {
  command = plan
  assert {
    condition     = [for c in data.aws_iam_policy_document.trust.statement[0].condition : tolist(c.values) if c.variable == "identity.anthropic.com/agents:sub"][0][0] == "wimse://identity.anthropic.com/org/org_01TEST/agent/*"
    error_message = "trust policy missing prefix"
  }
  assert {
    condition     = [for c in data.aws_iam_policy_document.trust.statement[0].condition : c.test if c.variable == "identity.anthropic.com/agents:sub"][0] == "StringLike"
    error_message = "expected StringLike"
  }
  assert {
    condition     = contains(output.allowed_hosts, "monitoring.us-east-1.amazonaws.com")
    error_message = "hosts"
  }
}

run "pinned_agents" {
  command = plan
  variables {
    agent_subjects = ["wimse://identity.anthropic.com/org/org_01TEST/agent/agt_123"]
  }
  assert {
    condition     = [for c in data.aws_iam_policy_document.trust.statement[0].condition : c.test if c.variable == "identity.anthropic.com/agents:sub"][0] == "StringEquals"
    error_message = "expected only StringEquals"
  }
}

run "reject_wildcard_prefix" {
  command = plan
  variables {
    subject_prefix = "wimse://identity.anthropic.com/org/*/agent/"
  }
  expect_failures = [var.subject_prefix]
}
