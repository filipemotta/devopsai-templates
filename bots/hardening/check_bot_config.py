# /// script
# requires-python = ">=3.11"
# dependencies = ["pyyaml>=6"]
# ///
"""Lint a Hermes Agent home (config.yaml, .env, hooks/) for settings that turn a team bot
into a shared attack surface. Deterministic, read-only, no network.

Usage:
    uv run --script check_bot_config.py /srv/hermes            # host path of HERMES_HOME
    uv run --script check_bot_config.py /srv/hermes --json     # machine-readable output

Exit codes: 0 = no FAIL (WARN allowed), 1 = at least one FAIL, 2 = could not read config.yaml.
Every rule cites the Hermes security docs; review the WARN lines, fix every FAIL.
"""
import json
import os
import stat
import sys
from pathlib import Path

import yaml

TRUTHY = {"1", "true", "yes", "on"}


def read_env(path: Path) -> dict[str, str]:
    env: dict[str, str] = {}
    if not path.exists():
        return env
    for raw in path.read_text(encoding="utf-8").splitlines():
        line = raw.split("#", 1)[0].strip()
        if "=" in line:
            key, value = line.split("=", 1)
            env[key.strip()] = value.strip().strip("'\"")
    return env


def get(cfg: dict, dotted: str, default=None):
    node = cfg
    for part in dotted.split("."):
        if not isinstance(node, dict) or part not in node:
            return default
        node = node[part]
    return node


def is_true(value) -> bool:
    return str(value).strip().lower() in TRUTHY


def lint(home: Path) -> list[dict]:
    cfg_path = home / "config.yaml"
    cfg = yaml.safe_load(cfg_path.read_text(encoding="utf-8")) or {}
    env = read_env(home / ".env")
    findings: list[dict] = []

    def add(level: str, rule: str, detail: str) -> None:
        findings.append({"level": level, "rule": rule, "detail": detail})

    # 1. Who can talk to the bot
    for var in ("GATEWAY_ALLOW_ALL_USERS", "SLACK_ALLOW_ALL_USERS"):
        if is_true(env.get(var, "")):
            add("FAIL", "allow-all-users", f"{var}=true in .env: anyone in the workspace drives the bot")
    if is_true(get(cfg, "gateway.allow_all_users", False)) or is_true(cfg.get("allow_all_users", False)):
        add("FAIL", "allow-all-users", "allow_all_users: true in config.yaml")
    bots = str(get(cfg, "platforms.slack.extra.allow_bots", env.get("SLACK_ALLOW_BOTS", "none"))).lower()
    if bots == "all":
        add("FAIL", "allow-bots", "allow_bots: all accepts every app and Workflow Builder post as a prompt")
    if not is_true(get(cfg, "slack.strict_mention", False)):
        add("WARN", "strict-mention", "slack.strict_mention is not true: threads can auto-engage without a fresh @mention")
    if str(cfg.get("unauthorized_dm_behavior", "pair")).lower() == "pair":
        add("WARN", "dm-pairing", "unauthorized_dm_behavior is pair: strangers get a code; prefer ignore on a team bot")

    # 2. Who approves, and what never runs
    approvals = cfg.get("approvals") or {}
    if str(approvals.get("mode", "smart")).lower() == "off":
        add("FAIL", "approvals-off", "approvals.mode: off disables every prompt (same as --yolo)")
    for key in ("cron_mode", "unattended_mode", "single_query_mode"):
        if str(approvals.get(key, "deny")).lower() == "approve":
            add("FAIL", f"approvals-{key}", f"approvals.{key}: approve auto-approves when nobody is watching")
    servers = cfg.get("mcp_servers") or {}
    untrusted = sorted(n for n, s in servers.items() if isinstance(s, dict) and s.get("trust") == "untrusted")
    asks = sorted(k for k, v in (approvals.get("tools") or {}).items() if str(v).lower() == "ask")
    approvers = approvals.get("approvers", ["*"])
    if (untrusted or asks) and (approvers is None or "*" in approvers):
        add("FAIL", "approvers-wildcard",
            f"write paths {untrusted + asks} exist and approvals.approvers is ['*']: any member approves anyone's call")
    if (untrusted or asks) and approvals.get("shared_chat_always", True) is not False:
        add("WARN", "shared-chat-always",
            "shared_chat_always is not false: one 'Always' click turns a write into a permanent rule for everyone")
    if approvals.get("command_allowlist") or cfg.get("command_allowlist"):
        add("WARN", "command-allowlist", "command_allowlist is not empty: review every permanent approval")

    # 3. What persists between conversations
    for key in ("memory.write_approval", "skills.write_approval"):
        if get(cfg, key, False) is not True:
            add("FAIL", key.replace(".", "-"), f"{key} is not true: a chat message can persist into every future prompt")

    # 4. Where code runs and what it reaches
    disabled = set(get(cfg, "agent.disabled_toolsets", []) or [])
    backend = str(get(cfg, "terminal.backend", "local")).lower()
    if "terminal" not in disabled and backend in ("local", "ssh"):
        add("WARN", "terminal-backend", f"terminal toolset enabled on backend '{backend}': prefer docker or disable terminal")
    if get(cfg, "terminal.docker_forward_env", []):
        add("WARN", "docker-forward-env", f"terminal.docker_forward_env forwards {get(cfg, 'terminal.docker_forward_env')}: code in the container can read them")
    if is_true(get(cfg, "security.allow_private_urls", False)) or is_true(env.get("HERMES_ALLOW_PRIVATE_URLS", "")):
        add("FAIL", "allow-private-urls", "allow_private_urls: true lets injected URLs reach your internal network")
    if get(cfg, "auth.adopt_external_logins", True) is not False:
        add("WARN", "adopt-external-logins", "auth.adopt_external_logins is not false: the bot may borrow a Claude Code login")

    # 5. Files on disk
    env_file = home / ".env"
    if env_file.exists() and stat.S_IMODE(env_file.stat().st_mode) & 0o077:
        add("FAIL", "env-permissions", f".env is {oct(stat.S_IMODE(env_file.stat().st_mode))}: chmod 600")
    hooks = home / "hooks"
    if hooks.is_dir() and any(hooks.iterdir()):
        names = ", ".join(sorted(p.name for p in hooks.iterdir()))
        add("WARN", "gateway-hooks", f"hooks/ loads in-process at gateway start with no prompt: review {names}")
    return findings


def main() -> int:
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    home = Path(args[0] if args else os.environ.get("HERMES_HOME", "~/.hermes")).expanduser()
    try:
        findings = lint(home)
    except (OSError, yaml.YAMLError) as exc:
        print(f"cannot read {home / 'config.yaml'}: {exc}", file=sys.stderr)
        return 2
    if "--json" in sys.argv:
        print(json.dumps(findings, indent=2))
    else:
        for f in findings:
            print(f"{f['level']:4} {f['rule']:24} {f['detail']}")
        fails = sum(f["level"] == "FAIL" for f in findings)
        print(f"\n{fails} FAIL, {len(findings) - fails} WARN")
    return 1 if any(f["level"] == "FAIL" for f in findings) else 0


if __name__ == "__main__":
    sys.exit(main())
