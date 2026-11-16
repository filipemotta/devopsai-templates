#!/bin/bash
# upgrade-check.sh: the evidence the rubric grades. Run it after editing the code.
# Per environment: lock complete for the team platforms, validate, tflint and the plan
# actions. Prints ONE JSON with addresses and counts only, never attribute values.
# The same script runs again in the PR's CI: the grader is not the gate.
set -uo pipefail
repo="${UPGRADE_REPO:-/workspace/infra}"
platforms="${LOCK_PLATFORMS:-linux_amd64 linux_arm64 darwin_arm64}"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export TF_VAR_plan_only=true TF_IN_AUTOMATION=1

lock_args=()
for p in $platforms; do lock_args+=("-platform=$p"); done

for dir in "$repo"/envs/*/; do
  ws=$(basename "$dir"); log="$work/$ws.log"

  # 1. Lock complete: re-locking for every platform must not change the committed file
  cp "$dir/.terraform.lock.hcl" "$work/$ws.lock"
  terraform -chdir="$dir" providers lock "${lock_args[@]}" >"$log" 2>&1
  if cmp -s "$dir/.terraform.lock.hcl" "$work/$ws.lock"; then lock_complete=true; else lock_complete=false; fi
  cp "$work/$ws.lock" "$dir/.terraform.lock.hcl"   # the check never edits the repo

  # 2. Init against the committed lock, then validate (warnings include deprecations)
  if ! terraform -chdir="$dir" init -input=false -lockfile=readonly -no-color >>"$log" 2>&1; then
    tail -n 15 "$log" | jq -Rs --arg ws "$ws" --argjson lc "$lock_complete" \
      '{workspace: $ws, status: "init_error", lock_complete: $lc, error_tail: .}' >"$work/$ws.json"
    continue
  fi
  validate=$(terraform -chdir="$dir" validate -json -no-color | jq -c \
    '{valid, error_count, warning_count,
      summaries: ([.diagnostics[]? | "\(.severity): \(.summary)"] | unique)}')

  # 3. tflint with the plugins baked into the image (TFLINT_PLUGIN_DIR)
  lint=$(tflint --chdir="$dir" --format=json --force | jq -c \
    '{issues: (.issues | length), errors: (.errors | length),
      rules: ([.issues[].rule.name] | unique)}')

  # 4. Plan with the plan-only role; keep only actions and addresses
  terraform -chdir="$dir" plan -lock=false -input=false -no-color -detailed-exitcode \
    -out=tfplan >>"$log" 2>&1
  if [ $? -eq 1 ]; then
    status=plan_error; plan=null
  else
    status=ok
    plan=$(terraform -chdir="$dir" show -json tfplan | jq -c \
      '[.resource_changes[]? | select(.mode == "managed" and .change.actions != ["no-op"])]
       | {create: map(select(.change.actions == ["create"])) | length,
          update: map(select(.change.actions == ["update"])) | length,
          delete_or_replace: map(select(.change.actions | index("delete"))
                                 | {address, actions: .change.actions})}')
  fi
  rm -f "$dir/tfplan"
  jq -n --arg ws "$ws" --arg st "$status" --argjson lc "$lock_complete" \
    --argjson v "$validate" --argjson l "$lint" --argjson p "$plan" \
    --arg tail "$( [ "$status" = ok ] || tail -n 15 "$log")" \
    '{workspace: $ws, status: $st, lock_complete: $lc, validate: $v, tflint: $l, plan: $p,
      error_tail: (if $st == "ok" then null else $tail end)}' >"$work/$ws.json"
done

jq -s --arg files "$(git -C "$repo" status --porcelain | awk '{print $2}')" \
  '{generated_at: (now | todate),
    changed_files: ($files | split("\n") | map(select(length > 0))),
    workspaces: .}' "$work"/*.json
