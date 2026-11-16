# Terraform provider upgrade with an outcome and a rubric (Claude Managed Agents)

A weekly scheduled deployment that upgrades **one** Terraform provider in your infrastructure repo,
adapts the code to the provider's breaking changes, proves per environment that the plan is safe,
and opens a pull request. A human reviews and applies. Companion to sections 5.9.8 and 5.9.9 of
*The AI-Native DevOps Engineer*.

What makes it different from a version-bump bot: the deployment starts the session with a
`user.define_outcome` event instead of a plain message. A grader checks the rubric in its own context
window and sends the agent back (up to `max_iterations`) until the evidence passes.

## Layout

```
platform-agents/                    # applied with `ant apply` (plan on PR, apply on merge)
  agents/tf-upgrade.md              # Opus 5.5, GitHub MCP limited to 4 tools, web_fetch on github.com only
  deployments/weekly-provider-upgrade.yaml   # cron + budget + user.define_outcome with the rubric
  environments/upgrade-runner.yaml  # self_hosted
  vaults/github-upgrade.yaml        # name only; the PAT goes in through the CLI
worker/                             # runs in YOUR account (same host as terraform-drift)
  spawn.sh                          # clone (read-only key), plan-only role, one container per run
  Dockerfile                        # terraform + tflint (plugins baked in) + ant, no provider mirror
  provider-scan.sh                  # which providers are behind, from the registry versions API
  upgrade-check.sh                  # the evidence: lock, validate, tflint, plan actions (no values)
infra-repo/                         # files that live in the infrastructure repo
  upgrades/hold.yaml                # human-approved holds, each with an expiry
  .github/workflows/upgrade-gate.yml  # reruns upgrade-check.sh on the PR: the real gate
```

## Why self-hosted

The plan needs AWS credentials. A cloud sandbox would need an `environment_variable` vault credential,
which breaks SigV4 signing; the worker instead assumes the read-only `terraform-plan-readonly` role
inside your account, so an `apply` is denied by IAM. On a self-hosted sandbox the files stay on your
worker, so the rubric only grades what reaches the session: the `upgrade-check.sh` JSON and the PR URL.

## Setup

1. Reuse the worker host and the plan-only role from `../terraform-drift` (instance profile that can
   only assume that role). Create a Docker network `upgrade-egress` that reaches AWS, the Anthropic API,
   `registry.terraform.io` and `releases.hashicorp.com` (plus GitHub release hosts if you use
   third-party providers).
2. Build `upgrade-runner` from `worker/`. Run `tflint --init` at build time with your repo's
   `.tflint.hcl` and copy the plugin directory into `tflint-plugins/`.
3. Copy `worker/upgrade-check.sh` to `scripts/` in the infra repo and add `infra-repo/` files there.
   Protect `main` with a ruleset: PR required, CODEOWNERS review, the `upgrade-gate` check required.
4. `ant apply --dry-run platform-agents/`, then `ant apply platform-agents/`.
5. Add the GitHub credential to the vault (fine-grained PAT on the infra repo only:
   Contents read/write, Pull requests read/write, Metadata read):
   ```bash
   ant beta:vaults:credentials create --vault-id "$VAULT_ID" <<'YAML'
   display_name: GitHub MCP (provider upgrade)
   auth:
     type: static_bearer
     mcp_server_url: https://api.githubcopilot.com/mcp/
     token: github_pat_...
   YAML
   ```
6. On the host: `ant beta:worker poll --on-work /opt/upgrade/spawn.sh` as a systemd service.
7. Rehearse outside the cron: `ant beta:deployments run --deployment-id "$DEPLOYMENT_ID"` and watch the
   `span.outcome_evaluation_end` events (`satisfied`, `needs_revision`, `max_iterations_reached`, `failed`).

## What it never does

Apply, merge, run `terraform state`/`import`, edit `upgrades/hold.yaml`, silence an error with
`allow_unsafe_*` or `ignore_changes`, or bump Terraform core together with a provider.

## Sources

- Define outcomes: https://platform.claude.com/docs/en/managed-agents/define-outcomes
- Scheduled deployments: https://platform.claude.com/docs/en/managed-agents/scheduled-deployments
- Self-hosted sandboxes: https://platform.claude.com/docs/en/managed-agents/self-hosted-sandboxes
- Web tool restrictions: https://platform.claude.com/docs/en/managed-agents/tools-web-restrictions
- ant apply: https://platform.claude.com/docs/en/cli-sdks-libraries/cli/apply
- Provider registry protocol and dependency lock file: https://developer.hashicorp.com/terraform/internals/provider-registry-protocol, https://developer.hashicorp.com/terraform/language/files/dependency-lock
- AWS provider v6 upgrade guide: https://registry.terraform.io/providers/hashicorp/aws/latest/docs/guides/version-6-upgrade
- GitHub MCP server tools: https://github.com/github/github-mcp-server
