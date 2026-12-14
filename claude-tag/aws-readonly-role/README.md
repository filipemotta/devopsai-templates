# Claude Tag: read-only AWS role with federated agent access

Terraform for an IAM role that Claude Tag assumes with a short-lived identity token
(`AssumeRoleWithWebIdentity`). No AWS access key is stored in Claude: Agent Proxy signs each
request outside the sandbox with 1-hour credentials.

Guide: section 4.12.7 of *The AI-Native DevOps Engineer*.
Official docs: https://claude.com/docs/claude-tag/admins/federated-access/aws

## What it creates

- IAM OIDC provider `https://identity.anthropic.com/agents` (audience `sts.amazonaws.com`). The `/agents` path is required.
- Role with a trust policy that requires the audience AND your organization's subject prefix
  (`StringLike`), or a list of full agent subjects (`StringEquals`) once you know them.
- Inline read-only policy for incident triage: CloudWatch alarms and metrics, ECS, EKS describe,
  EC2 instances, target health, CloudTrail `LookupEvents`, and CloudWatch Logs limited to the
  log group prefixes you pass.

## Use

```bash
terraform init
terraform test          # mock provider, no AWS credentials needed
terraform apply \
  -var 'subject_prefix=wimse://identity.anthropic.com/org/<org id>/agent/' \
  -var 'log_group_prefixes=["/aws/ecs/checkout","/aws/ecs/payments"]'
terraform output allowed_hosts
```

Then, in claude.ai admin settings > Claude Tag > Federated agent access > Cloud roles:
role ARN, the `allowed_hosts` output (plus `sts.amazonaws.com` only for the first check), the
trust-policy checkbox and a bundle applied to the channels that need it, nothing broader.

## Harden after the first sign-in

1. Run the connectivity check from the docs in the target channel, then remove `sts.amazonaws.com` from the allowed hosts.
2. In CloudTrail (us-east-1), read the `sub` of the `AssumeRoleWithWebIdentity` event.
3. Re-apply with `-var 'agent_subjects=["wimse://.../agent/<agent id>"]'` so only that channel can assume the role.
   Agent IDs change when a channel is deleted and recreated or shared across an Enterprise Grid.

## Limits

- Commercial AWS partition only (no GovCloud, no China).
- Hosts such as `logs.us-east-1.amazonaws.com` serve every AWS account: the allowed hosts limit services,
  the role policy limits accounts and resources. Never use `*.amazonaws.com`.
- Reading is not harmless: logs and metrics go to the model and stay in the channel's transcripts.
