# bots/hardening

Security baseline for always-on team bots (Hermes Agent, with a Claude Tag checklist).
Companion to section 13.9 of *The AI-Native DevOps Engineer*.

| File | What it does |
|---|---|
| `config.hardening.yaml` | Blocks to merge into the bot's `config.yaml`: named approvers, no permanent approvals in shared chats, per-tool deny rules that hold even under `--yolo`, staged memory and skill writes, strict mentions, no bot-to-bot prompts |
| `check_bot_config.py` | Deterministic, read-only lint of a Hermes home (`config.yaml`, `.env`, `hooks/`). Exit 1 on any FAIL, so it can gate the PR that changes the bot config |
| `redteam-checklist.md` | Injection rehearsal with expected results, for Hermes and Claude Tag |

## Use

```bash
uv run --script check_bot_config.py /srv/hermes          # host path of HERMES_HOME
uv run --script check_bot_config.py /srv/hermes --json   # for CI annotations
```

Keep the bot config in a repository and run the lint in CI on every change to it. The lint does
not replace the rehearsal: it proves the settings, the rehearsal proves the behavior.

## Assumptions

- Hermes Agent with the read-only bot from section 4.12.5 and, optionally, the on-call bot from
  section 9.10 (`bots/hermes-oncall`).
- Tool names follow the Hermes MCP prefix (`mcp_<server>_<tool>`); the globs in
  `config.hardening.yaml` also match a double-underscore form. Confirm with `/tools` and
  `hermes approvals test` (exit 0 allow, 2 ask, 3 deny).
- Replace the Slack Member IDs and channel IDs with yours.

Docs: Hermes security guide (approvals, user authorization, container isolation, MCP credential
handling), Hermes Slack guide (`strict_mention`, `allow_bots`, `allowed_channels`), Claude Tag
security and data handling, restrict access, audit.
