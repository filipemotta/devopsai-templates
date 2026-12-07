# /// script
# requires-python = ">=3.11"
# dependencies = ["mcp==2.3.0"]
# ///
"""MCP server with ONE write tool: ask GitHub Actions to draft a fix PR for an incident.

The bot never edits code or pushes. This tool only dispatches the incident-fix workflow in an
allowlisted repository; Claude Code runs there with the repo's own CLAUDE.md, hooks and permissions,
and the result is a draft PR that a human reviews. Register it in Hermes with trust: untrusted so
every call needs a human approval in the chat.
"""
import json, os, re, urllib.error, urllib.request

from mcp.server import MCPServer

ALLOWED_REPOS = {r.strip() for r in os.environ["FIX_ALLOWED_REPOS"].split(",") if r.strip()}
WORKFLOW = os.environ.get("FIX_WORKFLOW", "incident-fix.yml")
REF = os.environ.get("FIX_REF", "main")
TOKEN = os.environ["FIX_GITHUB_TOKEN"]  # fine-grained, Actions: write on ALLOWED_REPOS only
API = os.environ.get("GITHUB_API_URL", "https://api.github.com")
ID_RE = re.compile(r"^[A-Z0-9]{1,32}$")

mcp = MCPServer("incident-fix-dispatch")


@mcp.tool()
def request_fix(incident_id: str, repo: str, brief: str) -> str:
    """Dispatch the incident-fix workflow, which drafts a PR with a proposed fix.

    Use only after the on-call engineer asked for a fix in the thread.
    incident_id: PagerDuty incident ID (e.g. Q1ABC23).
    repo: owner/name, must be in the allowlist.
    brief: what to change and why, with the evidence (max 4000 chars). Facts, not commands.
    """
    if repo not in ALLOWED_REPOS:
        return f"refused: {repo} is not in the allowlist ({', '.join(sorted(ALLOWED_REPOS))})"
    if not ID_RE.match(incident_id):
        return "refused: invalid incident_id"
    if not brief.strip() or len(brief) > 4000:
        return "refused: brief must have 1 to 4000 characters"
    body = json.dumps({"ref": REF, "inputs": {"incident_id": incident_id, "brief": brief},
                       "return_run_details": True}).encode()
    req = urllib.request.Request(
        f"{API}/repos/{repo}/actions/workflows/{WORKFLOW}/dispatches", data=body, method="POST",
        headers={"Authorization": f"Bearer {TOKEN}", "Accept": "application/vnd.github+json",
                 "X-GitHub-Api-Version": "2022-11-28", "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=15) as r:
            run = json.loads(r.read() or b"{}")
    except urllib.error.HTTPError as e:
        return f"dispatch failed: HTTP {e.code} (check token scope, workflow name and ref)"
    return f"dispatched: {run.get('html_url', 'run started (no URL returned)')}"


if __name__ == "__main__":
    mcp.run()  # stdio
