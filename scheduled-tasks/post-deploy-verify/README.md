# Scheduled task: post-deploy verification fired by CI

A Claude Code cloud scheduled task (formerly "routine") with an **API trigger**. Your CD pipeline
POSTs to the task's `/fire` endpoint after each production deploy; the task runs smoke checks, reads
new errors through a connector and posts one GO/NO-GO line to the release channel.

Guide: section 4.12.8 of *The AI-Native DevOps Engineer*.
Docs: https://code.claude.com/docs/en/routines

## Files

- `prompt.md`: the saved prompt. It opts in to the `routine-fire-payload` block explicitly and
  validates the two fields it uses; fire text always arrives labeled as untrusted data.
- `.claude/settings.json`: commit it to the repository the task clones. Cloud runs start in auto
  mode; deny rules keep the run from pushing, opening PRs or touching infrastructure.
- `notify-claude.yml`: GitHub Actions job that fires the task with the SHA and the run URL.

## Setup

1. claude.ai/code/routines > New task: name, `prompt.md`, the repository, a model.
2. Cloud environment: Limited network access, add only the domains the smoke test needs; keep API
   keys as network secrets, not environment variables.
3. Connectors: remove everything except Sentry and Slack.
4. Trigger: API. Copy the Fire URL and generate the token (shown once) into the CI secrets.

## Know before you rely on it

- Research preview: the `/fire` API ships under the `experimental-cc-routine-2026-04-01` beta header.
- The task belongs to the account that created it: its Slack posts and GitHub actions appear as that person.
  Use an account the team controls for team processes.
- Limits: 30 fires per hour per task (Run now, API and one-off re-runs share it); schedules no more often than hourly.
