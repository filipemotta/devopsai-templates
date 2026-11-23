---
name: Weekly rightsizing (prod-eu)
agent: ../agents/k8s-rightsizing.md
environment_id: ../environments/rightsizing-runner.yaml
vault_ids:
  - ../vaults/github-rightsizing.yaml
resources:
  - path: ../memory_stores/rightsizing-ledger.yaml
    access: read_write
schedule:
  type: cron
  expression: "0 7 * * 2"       # Tuesdays 07:00 UTC: the 14-day window always holds two full weekends
  timezone: UTC
budget:
  type: limit
  max_list_cost:
    amount: "400"               # cents: US$ 4 per run, not cumulative
    currency: USD
---
Run the weekly rightsizing proposal for cluster prod-eu.
