# Continuous Kubernetes rightsizing with Managed Agents (proposals by PR to the GitOps repo)

A scheduled Claude Managed Agents deployment that, every week, compares what each listed
workload requests with what it actually used over the last 14 days in Prometheus, and opens
ONE pull request in the GitOps repository with new CPU/memory requests. Argo CD (or Flux)
applies only what a human merges. Companion to sections 7.8.1 / 7.8.2 of
*The AI-Native DevOps Engineer*.

## Why it is built this way

- **Git stays the source of truth.** VPA in `Recreate`/`InPlaceOrRecreate` mode changes pods
  behind the GitOps repo, and the VPA docs say not to combine it with an HPA on the same
  resource. Here the change is a reviewed diff in the repo that Argo CD already syncs.
- **The math is deterministic.** `rightsizing-scan.sh` computes the recommendation with the
  VPA recommender's defaults (CPU p90 + 15% margin, memory bump 1.2x after an OOM kill) and a
  stricter memory rule (highest peak of the window + 15%, not a percentile). The agent never
  does arithmetic on usage; it explains, applies guardrails, edits YAML and writes the PR.
- **Guardrails in the script, not only in the prompt.** No recommendation with less than 7
  days of data or with query errors; no memory cut after an OOM kill; no CPU cut while the
  container is throttled more than 10% of periods; at most -50% per PR; changes under 15% are
  ignored; CPU limits are never touched.
- **HPA-aware.** A Utilization target is a percentage of the request. When a request changes,
  the PR adjusts `averageUtilization` so pods scale out at the same absolute usage.
- **No cluster credentials.** The worker pod has `automountServiceAccountToken: false` and a
  NetworkPolicy that only reaches Prometheus (9090), DNS and 443. It cannot write to the
  cluster because it has nothing to authenticate with.
- **Memory vs decisions.** The `rightsizing-ledger` memory store keeps what was proposed,
  merged and declined, so a declined change is not re-proposed for 30 days. Permanent
  exceptions live in `rightsizing/holds.yaml`, edited by humans, with an expiry.

## Layout

```
platform-agents/                          # applied with `ant apply` (plan on PR, apply on merge)
  agents/k8s-rightsizing.md               # Sonnet 5.5, GitHub MCP with 5 tools, no web tools
  deployments/weekly-rightsizing.md       # cron 0 7 * * 2 UTC, US$ 4 budget per run
  environments/rightsizing-runner.yaml    # type: self_hosted, dedicated to this agent
  memory_stores/rightsizing-ledger.yaml
  vaults/github-rightsizing.yaml          # name only; the PAT goes in through the CLI
k8s/worker.yaml                           # Namespace, SA without token, ConfigMap, Deployment, NetworkPolicy
worker/
  Dockerfile                              # ant + curl + jq, non-root
  rightsizing-scan.sh                     # the only command the agent runs
gitops-repo/rightsizing/
  targets.yaml                            # which workloads, which file and YAML path, owners
  holds.yaml                              # human exceptions with expiry
```

## Prerequisites

- Prometheus with kube-state-metrics, cAdvisor and the kubernetes-mixin recording rules
  (`node_namespace_pod_container:*`, `namespace_workload_pod:kube_pod_owner:relabel`).
  kube-prometheus-stack installs all of them.
- Retention longer than `WINDOW` (Prometheus defaults to 15d). For 30-day windows, point
  `PROMETHEUS_URL` at Thanos/Mimir and set `PROM_EXTRA_SELECTOR` to the cluster label.
- A fine-grained GitHub PAT on the GitOps repo only: Contents and Pull requests read/write.
  Branch protection on `main` with required review and CODEOWNERS on `rightsizing/`.

## Setup

```bash
# 1. Environment key (generated in the Console) as a Kubernetes Secret, from your secrets manager
kubectl -n rightsizing create secret generic anthropic-environment \
  --from-literal=id="$ANTHROPIC_ENVIRONMENT_ID" --from-literal=key="$ANTHROPIC_ENVIRONMENT_KEY"

# 2. Worker (normally through Argo CD / Flux)
kubectl apply -f k8s/worker.yaml

# 3. Try the scan by hand before giving it to the agent
kubectl -n rightsizing exec deploy/rightsizing-worker -- \
  /opt/rightsizing/rightsizing-scan.sh payments payment-api app | jq .

# 4. Agent, memory store, vault, deployment (from your machine or CI, with the API key)
ant apply --dry-run platform-agents/ && ant apply platform-agents/
ant beta:deployments run --deployment-id "$DEPLOYMENT_ID"     # rehearsal before the cron
```

## What it never does

Write to the cluster, merge, change CPU limits, remove limits, resize workloads not listed in
`targets.yaml`, or edit `targets.yaml` / `holds.yaml`.

## Limits

- Deployments only (the scan joins pods to Deployments through their ReplicaSets).
  StatefulSets and DaemonSets need `workload_type` changed in the script.
- One container per target. Sidecars injected by a mesh are not in the GitOps repo; list them
  separately only if their resources are set in your manifests.
- Usage history reflects the old requests: a container that was CPU-throttled or memory-starved
  used less than it needed. That is why throttling and OOM kills block cuts.
