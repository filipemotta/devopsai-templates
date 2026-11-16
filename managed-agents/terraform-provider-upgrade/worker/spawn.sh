#!/bin/bash
# spawn.sh: the poller (ant beta:worker poll --on-work spawn.sh) calls this once per claimed session.
# Same host and plan-only role as terraform-drift; only the image and the egress network change.
set -euo pipefail

run="/srv/upgrade/$ANTHROPIC_SESSION_ID"
mkdir -p "$run"

# 1. Code: shallow clone of main with a READ-ONLY deploy key that stays on the host.
#    Writes go through the GitHub MCP (push_files), never through git credentials in the sandbox.
GIT_SSH_COMMAND="ssh -i /etc/upgrade/deploy_key -o IdentitiesOnly=yes" \
  git clone --quiet --depth 1 --branch main git@github.com:acme/infra.git "$run/infra"

# 2. Credential: 1 hour on the plan-only role (section 5.9.5); apply is denied by IAM
creds=$(aws sts assume-role \
  --role-arn arn:aws:iam::111122223333:role/terraform-plan-readonly \
  --role-session-name "upgrade-${ANTHROPIC_SESSION_ID: -20}" \
  --duration-seconds 3600 --query Credentials --output json)
export AWS_ACCESS_KEY_ID=$(jq -r .AccessKeyId <<<"$creds")
export AWS_SECRET_ACCESS_KEY=$(jq -r .SecretAccessKey <<<"$creds")
export AWS_SESSION_TOKEN=$(jq -r .SessionToken <<<"$creds")

# 3. One throwaway container per run. "upgrade-egress" reaches AWS, Anthropic,
#    registry.terraform.io and releases.hashicorp.com (where hashicorp/* providers download from).
exec docker run --rm --user 1000:1000 --cap-drop ALL --security-opt no-new-privileges \
  --network upgrade-egress \
  -e ANTHROPIC_SESSION_ID -e ANTHROPIC_ENVIRONMENT_KEY -e ANTHROPIC_WORK_ID \
  -e ANTHROPIC_ENVIRONMENT_ID -e ANTHROPIC_BASE_URL \
  -e AWS_ACCESS_KEY_ID -e AWS_SECRET_ACCESS_KEY -e AWS_SESSION_TOKEN -e AWS_REGION=us-east-1 \
  -v "$run":/workspace \
  upgrade-runner:1.0.0
