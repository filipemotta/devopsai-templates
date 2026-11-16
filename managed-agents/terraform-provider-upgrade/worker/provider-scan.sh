#!/bin/bash
# provider-scan.sh: which providers are behind, per environment.
# Reads envs/*/.terraform.lock.hcl, asks the public registry for the published versions
# (provider registry protocol, GET /v1/providers/:namespace/:type/versions) and prints ONE JSON.
set -euo pipefail
repo="${UPGRADE_REPO:-/workspace/infra}"
registry="${TF_REGISTRY_URL:-https://registry.terraform.io}"
locked=$(mktemp)
trap 'rm -f "$locked"' EXIT

# provider "registry.terraform.io/hashicorp/aws" {
#   version     = "5.100.0"
for lock in "$repo"/envs/*/.terraform.lock.hcl; do
  env=$(basename "$(dirname "$lock")")
  awk -v env="$env" '
    /^provider "/ { src = $2; gsub(/"/, "", src) }
    /^[[:space:]]*version[[:space:]]*=/ && src != "" { v = $3; gsub(/"/, "", v); print env, src, v; src = "" }
  ' "$lock"
done >"$locked"

out='[]'
for src in $(awk '{print $2}' "$locked" | sort -u); do
  host=${src%%/*}; addr=${src#*/}
  [ "$host" = "registry.terraform.io" ] || continue   # private registry: out of scope here
  if ! versions=$(curl -fsS "$registry/v1/providers/$addr/versions" \
      | jq -r '.versions[].version' | grep -v -- '-' | sort -V); then
    out=$(jq --arg p "$addr" '. + [{provider: $p, error: "registry lookup failed"}]' <<<"$out")
    continue
  fi
  oldest=$(awk -v s="$src" '$2 == s {print $3}' "$locked" | sort -V | head -n 1)
  major=${oldest%%.*}
  out=$(jq --arg p "$addr" --arg o "$oldest" \
           --arg lm "$(grep -E "^${major}\." <<<"$versions" | tail -n 1)" \
           --arg la "$(tail -n 1 <<<"$versions")" \
           --arg e "$(awk -v s="$src" '$2 == s {print $1 "=" $3}' "$locked" | paste -sd, -)" \
    '. + [{provider: $p, locked_oldest: $o, latest_same_major: $lm, latest: $la,
           envs: ($e | split(","))}]' <<<"$out")
done

jq '{generated_at: (now | todate),
     providers: map(if .error then . else . + {
       behind_in_major: (.locked_oldest != .latest_same_major),
       major_available: ((.latest | split(".")[0]) != (.locked_oldest | split(".")[0]))
     } end)}' <<<"$out"
