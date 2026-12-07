# hermes-oncall: PagerDuty triage bot in Slack with fixes by PR

An on-call bot built on [Hermes Agent](https://github.com/NousResearch/hermes-agent). A PagerDuty
`incident.triggered` event becomes a sourced, read-only triage summary in `#incidents`. If the on-call
engineer asks for a fix in the thread and approves it, the bot dispatches a GitHub Actions workflow in
which Claude Code drafts a PR. The automatic path never reaches a write tool; the path that writes
requires a person.

Companion to section 9.10 (9.10.1 to 9.10.5) of *The AI-Native DevOps Engineer*. It extends the
read-only Slack bot from section 4.12 (same Hermes container, ClusterRole and read-only MCP servers).

## Files

| File | Where it goes | What it does |
|---|---|---|
| `pd_relay.py` | `/srv/hermes-relay/` on the bot host | Verifies `X-PagerDuty-Signature`, keeps only `incident.triggered`, forwards only the incident ID re-signed with Hermes generic V2, storm brake (10 runs / 10 min) |
| `pd-relay.service` | `/etc/systemd/system/` | Runs the relay on `127.0.0.1:9000`; publish it through your TLS proxy |
| `config.snippet.yaml` | merge into `/srv/hermes/config.yaml` | Webhook route with read-only toolsets, PagerDuty MCP (read-only), `fix` MCP server (`trust: untrusted`), `approvers: []`, channel skill binding |
| `skills/oncall-triage/SKILL.md` | `/srv/hermes/skills/oncall-triage/` | Triage order, service map, reply format, rules |
| `dispatch_fix.py` | `/srv/hermes/mcp/` | MCP server with one tool, `request_fix`: allowlisted repos, validated ID, `workflow_dispatch` only |
| `workflows/incident-fix.yml` | `.github/workflows/` of each allowlisted repo | Claude Code (`dontAsk`, no git, no network, spend cap) edits; deterministic steps open a draft PR with a GitHub App token |

## Secrets

| Secret | Scope |
|---|---|
| `PD_WEBHOOK_SECRET` (relay) | PagerDuty V3 webhook subscription signing secret |
| `WEBHOOK_SECRET` (Hermes) = `HERMES_ROUTE_SECRET` (relay) | Shared HMAC for the Hermes route |
| `PAGERDUTY_BOT_TOKEN` | User API Token of a dedicated PagerDuty user with the most restrictive role you have |
| `FIX_GITHUB_TOKEN` | Fine-grained token, Actions (write) on the allowlisted repos only |
| `ANTHROPIC_API_KEY`, `INCIDENT_FIX_APP_PRIVATE_KEY` + var `INCIDENT_FIX_APP_CLIENT_ID` | Repository secrets/vars for the workflow; the App needs Contents and Pull requests (write) |

## Notes

- The local `pagerduty-mcp` server is deprecated in favor of PagerDuty's hosted Remote MCP Server;
  this kit pins `pagerduty-mcp@1.1.0` (read-only unless `--enable-write-tools`).
- Always answer the `request_fix` approval with **Allow Once**. "Always" writes
  `mcp:fix/request_fix` to `command_allowlist` and removes the checkpoint for everyone.
- The bot never acknowledges, resolves, rolls back, restarts or scales. Those stay with people.
