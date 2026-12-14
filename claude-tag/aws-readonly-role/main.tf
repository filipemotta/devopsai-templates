# Read-only IAM role that Claude Tag assumes with a short-lived identity token
# (federated agent access). No access key is stored in Claude.
# Docs: https://claude.com/docs/claude-tag/admins/federated-access/aws

terraform {
  required_version = ">= 1.6"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

variable "subject_prefix" {
  description = "Subject prefix from Claude admin settings > Claude Tag > Federated agent access > Connect an AWS role. Copy it verbatim."
  type        = string

  validation {
    # The wildcard may only replace the agent ID at the end. Never before /agent/.
    condition     = can(regex("^wimse://identity\\.anthropic\\.com/org/[^/*]+/agent/$", var.subject_prefix))
    error_message = "Expected wimse://identity.anthropic.com/org/<org id>/agent/ (with the trailing slash, no wildcard)."
  }
}

variable "agent_subjects" {
  description = "Optional: full subjects (prefix + agent ID, read them in CloudTrail after the first sign-in). When set, the role trusts only these channels."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for s in var.agent_subjects : can(regex("^wimse://identity\\.anthropic\\.com/org/[^/*]+/agent/[^*]+$", s))])
    error_message = "Each subject must be a full subject without wildcards."
  }
}

variable "role_name" {
  type    = string
  default = "ClaudeTagPlatformReadOnly"
}

variable "log_group_prefixes" {
  description = "CloudWatch Logs groups Claude may read, as name prefixes (for example /aws/ecs/checkout)."
  type        = list(string)
}

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

resource "aws_iam_openid_connect_provider" "claude_tag" {
  # The /agents path is part of the issuer: the bare hostname fails every sign-in.
  url            = "https://identity.anthropic.com/agents"
  client_id_list = ["sts.amazonaws.com"]
}

data "aws_iam_policy_document" "trust" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.claude_tag.arn]
    }

    # Same audience for every organization: it does not identify yours.
    condition {
      test     = "StringEquals"
      variable = "identity.anthropic.com/agents:aud"
      values   = ["sts.amazonaws.com"]
    }

    # The subject is what limits the role to your organization (or to specific channels).
    condition {
      test     = length(var.agent_subjects) > 0 ? "StringEquals" : "StringLike"
      variable = "identity.anthropic.com/agents:sub"
      values   = length(var.agent_subjects) > 0 ? var.agent_subjects : ["${var.subject_prefix}*"]
    }
  }
}

resource "aws_iam_role" "claude_tag" {
  name               = var.role_name
  assume_role_policy = data.aws_iam_policy_document.trust.json
  # Claude always gets 1-hour credentials; max_session_duration has no effect here.
}

data "aws_iam_policy_document" "read" {
  statement {
    sid = "DescribeInfra"
    actions = [
      "cloudwatch:DescribeAlarms",
      "cloudwatch:GetMetricData",
      "cloudwatch:ListMetrics",
      "ecs:ListClusters",
      "ecs:ListServices",
      "ecs:DescribeServices",
      "ecs:ListTasks",
      "ecs:DescribeTasks",
      "eks:DescribeCluster",
      "ec2:DescribeInstances",
      "elasticloadbalancing:DescribeTargetGroups",
      "elasticloadbalancing:DescribeTargetHealth",
      "cloudtrail:LookupEvents",
      "logs:DescribeLogGroups",
      "logs:GetQueryResults",
    ]
    resources = ["*"]
  }

  statement {
    sid     = "ReadSelectedLogGroups"
    actions = ["logs:FilterLogEvents", "logs:StartQuery"]
    resources = [
      for p in var.log_group_prefixes :
      "arn:aws:logs:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:log-group:${p}*"
    ]
  }
}

resource "aws_iam_role_policy" "read" {
  name   = "platform-read"
  role   = aws_iam_role.claude_tag.id
  policy = data.aws_iam_policy_document.read.json
}

output "role_arn" {
  value = aws_iam_role.claude_tag.arn
}

output "allowed_hosts" {
  description = "Paste into 'Allowed AWS hosts'. Add sts.amazonaws.com only for the first connectivity check, then remove it."
  value = [for s in ["monitoring", "logs", "ecs", "eks", "ec2", "elasticloadbalancing", "cloudtrail"] :
  "${s}.${data.aws_region.current.region}.amazonaws.com"]
}
