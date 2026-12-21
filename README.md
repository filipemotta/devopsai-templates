# Templates for Claude Code + Cursor

This directory contains ready-to-use templates to configure your AI environment for DevOps.

## Structure

```
templates/
├── README.md                      # This file
├── cursorrules-devops.txt         # Basic .cursorrules
├── cursorrules-agent.txt          # Advanced .cursorrules for agents
├── CLAUDE-devops.md               # Basic CLAUDE.md
├── CLAUDE-complete.md             # Complete CLAUDE.md (all details)
├── CLAUDE-terraform-agent-teams.md # Agent Teams for Terraform refactoring
├── CLAUDE-incident-response-agent-teams.md # Agent Teams for incident war rooms
├── claude-settings.json           # .claude/settings.json (with hooks)
├── hooks/                         # Claude Code hooks
│   └── hooks-devops.json          # All DevOps hooks (PreToolUse, PostToolUse, Stop, etc.)
├── skills/                        # Claude Code skills by domain
│   ├── aws/                       # AWS-specific skills
│   │   ├── eks-upgrade/           # EKS upgrade verification (deprecated APIs, addons)
│   │   ├── karpenter-debug/       # Karpenter troubleshooting (NodeClaim, consolidation)
│   │   ├── karpenter-provision/   # Generate NodePool + EC2NodeClass configs
│   │   ├── eks-upgrade-preflight/ # Consolidated preflight gate (pluto+kubent+insights+drift)
│   │   ├── eks-upgrade-rollback-drill/ # Guided 5-layer rollback rehearsal
│   │   └── iam-review/            # AWS IAM least-privilege review
│   ├── gcp/                       # GCP-specific skills
│   │   ├── gke-multi-region-bootstrap/  # Agent-team provisioning across regions
│   │   └── gke-incident-triage/   # Read-only-first GKE incident response
│   ├── terraform/                 # Cloud-agnostic Terraform skills
│   ├── terraform-plan/
│   ├── terraform-review/
│   ├── kubernetes/                # Cloud-agnostic K8s skills
│   ├── k8s-debug/
│   ├── k8s-review/
│   ├── cicd/                      # CI/CD generic
│   ├── pipeline-debug/
│   ├── pipeline-review/
│   ├── observability/
│   ├── incident-debug/
│   ├── security/
│   ├── security-scan/
│   ├── finops/
│   ├── cost-review/
│   ├── gitops/
│   ├── governance/
│   │   ├── model-migration-audit/ # Read-only inventory for Claude model upgrades (IDs, API params, CI pins)
│   │   └── guardrail-audit/       # Read-only audit: fail-open hooks, onFailure "block", OTel audit telemetry
│   └── devops-general/
├── managed-agents/                # Claude Managed Agents (scheduled, self-hosted)
│   ├── terraform-drift/           # Daily read-only plan + drift triage (self-hosted worker, plan-only role)
│   ├── k8s-upgrade-readiness/     # Weekly upgrade-readiness verdict from a worker pod inside the cluster
│   ├── terraform-provider-upgrade/ # Weekly provider upgrade PR, graded by an outcome rubric (self-hosted)
│   └── k8s-rightsizing/           # Weekly CPU/memory request PR to the GitOps repo, from Prometheus usage
├── bots/                          # Always-on bots (Hermes Agent)
│   ├── hermes-oncall/             # PagerDuty triage in Slack, fixes by approved PR (relay, skill, MCP, workflow)
│   └── hardening/                 # Shared-channel bot security: config block, config lint for CI, injection rehearsal
├── claude-tag/                    # Claude Tag (Claude in Slack) admin setup
│   └── aws-readonly-role/         # Terraform: read-only IAM role via federated agent access (no stored key), with tests
├── scheduled-tasks/               # Claude Code cloud scheduled tasks (formerly routines)
│   └── post-deploy-verify/        # API-triggered GO/NO-GO after deploy: prompt, deny rules, CI job
├── subagents/                     # Specialized subagents
│   ├── k8s-troubleshoot.md        # Kubernetes troubleshooting
│   ├── terraform-reviewer.md      # Terraform security & cost review
│   ├── ci-security-analyst.md     # CI/CD vulnerability analysis
│   ├── incident-analyzer.md       # Production incident investigation
│   ├── eks-upgrade-validator.md   # Bake-state and fleet-wave validation gate
│   └── security-auditor.md        # Security audit & CVE triage
└── poc/                           # Reproducible proof-of-concept labs
    └── eks-karpenter-upgrade/     # EKS upgrade via Karpenter drift (8-step runbook)
```

## Configuration Files

### 1. `.cursorrules`

Defines the AI agent's behavior.

**Options:**
- `cursorrules-devops.txt` - Basic DevOps configuration
- `cursorrules-agent.txt` - Advanced configuration for agents

**Usage:**
```bash
cp templates/cursorrules-devops.txt .cursorrules
```

### 2. `CLAUDE.md`

Project context for Claude.

**Options:**
- `CLAUDE-devops.md` - Basic template to get started
- `CLAUDE-complete.md` - Complete template with all details
- `CLAUDE-eks-upgrade.md` - EKS upgrade project with Agent Teams validation
- `CLAUDE-terraform-agent-teams.md` - Agent Teams for Terraform refactoring
- `CLAUDE-incident-response-agent-teams.md` - Agent Teams for incident war rooms

**Usage:**
```bash
cp templates/CLAUDE-complete.md CLAUDE.md
# Edit with your project information
```

### 3. `.claude/settings.json`

Claude Code permissions, settings, and hooks. Includes PreToolUse safety checks, PostToolUse auto-validation (Terraform fmt, YAML lint), and Stop verification hooks.

**Usage:**
```bash
mkdir -p .claude
cp templates/claude-settings.json .claude/settings.json
```

### 4. `hooks-devops.json`

Standalone hooks configuration with all DevOps-specific hooks. Use this if you want to add hooks to an existing settings.json, or as a reference for building your own.

Includes:
- **SessionStart** - Auto-detect project type (Terraform, Docker, K8s)
- **PreToolUse** - Block destructive commands (terraform destroy, kubectl delete namespace, rm -rf, git push --force)
- **PostToolUse** - Auto-validate edited files (.tf, .yaml, Dockerfile) + audit logging
- **Stop** - Verify task completion before agent stops
- **SubagentStop** - Verify subagent task completion

**Usage:**
```bash
# Copy the hooks section into your existing .claude/settings.json
# Or use as standalone reference
cat templates/hooks/hooks-devops.json
```

## Specialized Subagents

Subagents go in `.claude/agents/` and are specialists in specific domains.

### k8s-troubleshoot.md
Kubernetes troubleshooting specialist.
- Pod, deployment, service diagnostics
- Log and event analysis
- Fix suggestions

**Usage:**
```bash
mkdir -p .claude/agents
cp templates/subagents/k8s-troubleshoot.md .claude/agents/
```

**Invoke:** `@k8s-troubleshoot the payment-service deployment has an error`

### terraform-reviewer.md
Terraform code reviewer focused on security and costs.
- Security Groups, IAM, encryption
- Cost optimization
- Best practices

**Usage:**
```bash
cp templates/subagents/terraform-reviewer.md .claude/agents/
```

**Invoke:** `@terraform-reviewer analyze all .tf files`

### ci-security-analyst.md
CI/CD pipeline security analyst.
- CVE triage
- Reachability analysis
- Supply chain security

**Usage:**
```bash
cp templates/subagents/ci-security-analyst.md .claude/agents/
```

**Invoke:** `@ci-security-analyst the workflow failed on Trivy scan`

### incident-analyzer.md
Production incident investigator.
- Temporal event correlation
- Pattern recognition
- Action recommendations

**Usage:**
```bash
cp templates/subagents/incident-analyzer.md .claude/agents/
```

**Invoke:** `@incident-analyzer the payment-api service has high latency`

### security-auditor.md
Security and compliance auditor.
- CVE triage with risk scoring
- Security configuration review
- Kubernetes security audit

**Usage:**
```bash
cp templates/subagents/security-auditor.md .claude/agents/
```

**Invoke:** `@security-auditor audit the production namespace security`

### devops-solution-architect.md
Cloud architect that plans and produces ADRs (Architecture Decision Records). Never writes infrastructure code.
- Mandatory discovery phase (SLA, compliance, budget, team profile)
- At least two options with pros/cons/cost, justified against the 6 Well-Architected pillars
- Output: `docs/ADR-XXXX-title.md` with Implementation Guidelines for the engineer agent
- Persistent agent memory (`memory: project`) to never contradict past decisions

**Usage:**
```bash
cp templates/subagents/devops-solution-architect.md .claude/agents/
```

**Invoke:** `use the devops-solution-architect to plan a remote backend for our Terraform state`

### devops-senior-engineer.md
Disciplined IaC executor for approved ADRs. Never makes architectural decisions.
- 7-step workflow: ADR discovery → MCP pre-validation → structuring → fmt/validate/tflint/checkov → staged execution (dev → staging → prod) → post-deploy validation → implementation report
- Mandatory tags including `ADR=ADR-XXXX` for decision-to-resource traceability
- Output: `docs/implementation/IMPL-ADR-XXXX-YYYY-MM-DD.md`
- Escalates to the architect when the ADR has structural problems

**Usage:**
```bash
cp templates/subagents/devops-senior-engineer.md .claude/agents/
```

**Invoke:** `use the devops-senior-engineer to implement ADR-0002`

## Complete Quick Setup

Run in your project directory:

```bash
# Create directory structure
mkdir -p .claude/agents

# Copy main configurations
cp /path/to/templates/cursorrules-agent.txt .cursorrules
cp /path/to/templates/CLAUDE-complete.md CLAUDE.md
cp /path/to/templates/claude-settings.json .claude/settings.json

# Copy all subagents
cp /path/to/templates/subagents/*.md .claude/agents/
```

## Execution Skills

Most skills in `skills/` are read-only (review, debug, analysis). These three are execution skills for the development inner loop:

### skills/terraform-deploy/
Runs `fmt → validate → plan → apply` per stack, in numeric order, always skipping the remote-backend stack. **Sandbox/dev only**: checks the workspace before applying and refuses production (production applies belong in CI with approval).

### skills/dockerfile-generator/
Detects the app language (Next.js, Node, .NET, Python, Go, Rust) and generates a production-ready Dockerfile (multi-stage, pinned alpine/distroless base, non-root UID 1001, HEALTHCHECK) plus `.dockerignore`, then auto-tests it: build, run, health-check poll, image size report and cleanup.

### skills/docker-push-ecr/
Builds with `--platform=linux/amd64` and pushes images to Amazon ECR (login per region, multiple app/URI pairs per run), verifying the pushed image with `aws ecr describe-images`.

**Usage:**
```bash
cp -r /path/to/templates/skills/terraform-deploy .claude/skills/
cp -r /path/to/templates/skills/dockerfile-generator .claude/skills/
cp -r /path/to/templates/skills/docker-push-ecr .claude/skills/
```

## Governance Skills

### skills/governance/model-migration-audit/
Read-only inventory for a Claude model upgrade (for example, to Claude Opus 5.5): every model pin and alias across API code, CI, Helm values, env vars, Claude Code settings and agent/skill frontmatter, plus the API parameters the current generation rejects with a 400 (disabled thinking, `budget_tokens`, forced `tool_choice`, sampling params, prefill). Produces a severity-ranked report and never edits files. `references/managed-settings.example.json` is a starting model policy (`availableModelsMatch: "exact"`, `maxEffortLevel`). Covered in section 3.10 of the guide.

**Usage:**
```bash
cp -r /path/to/templates/skills/governance/model-migration-audit .claude/skills/
# then, inside Claude Code:
/model-migration-audit
```

### skills/governance/guardrail-audit/
Read-only audit of a repository's Claude Code guardrails: policy hooks that fail open (no `"onFailure": "block"`, `exit 1` instead of `exit 2`, async `PreToolUse`, missing `jq`/`node` on the runner), guardrails that a repo or local settings file can remove, and `OTEL_*` settings that are ignored in repo settings or that turn audit signals off. Includes the manual fail-closed test. `references/managed-settings.audit.example.json` locks audit telemetry in managed policy (`requiredMinimumVersion` 2.1.307 for `claude_code.safety_event`) and force-enables a guardrails plugin; `references/otel-collector-audit.yaml` is a Collector logs pipeline that forwards only security events to a SIEM, with five detections. Covered in section 13.8 of the guide.

**Usage:**
```bash
cp -r /path/to/templates/skills/governance/guardrail-audit .claude/skills/
# then, inside Claude Code:
/guardrail-audit
```

## Agent Teams Templates (Opus 4.6+, recommended Opus 5.5 with explicit effort; cap cost with --max-budget-usd and maxTurns)

Agent Teams is an experimental Claude Code feature that enables multiple coordinated AI agents working in parallel with shared task lists. These templates configure Agent Teams for specific DevOps scenarios.

> Requires: `CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS=1` in `.claude/settings.json`

### CLAUDE-eks-upgrade.md
Complete EKS upgrade template with Agent Teams multi-agent validation.
- 4 agents: upgrade-coordinator, compatibility-checker, workload-validator, security-auditor
- Parallel validation of addons, APIs, workloads, and security
- GO / CONDITIONAL GO / NO-GO decision framework

### CLAUDE-terraform-agent-teams.md
Agent Teams configuration for Terraform infrastructure refactoring.
- 4 agents: refactor-planner, security-reviewer, cost-analyzer, blast-radius-mapper
- Parallel analysis of security, cost, and dependencies
- Safe state move script generation

### CLAUDE-incident-response-agent-teams.md
Agent Teams configuration for automated incident war rooms.
- 4 agents: incident-commander, logs-investigator, metrics-analyzer, deploy-auditor
- Parallel investigation across logs, metrics, and deployments
- RCA consolidation with confidence levels

**Usage:**
```bash
# Merge the relevant Agent Teams section into your CLAUDE.md
cat /path/to/templates/CLAUDE-terraform-agent-teams.md >> CLAUDE.md

# Enable Agent Teams in settings
echo '{ "env": { "CLAUDE_CODE_EXPERIMENTAL_AGENT_TEAMS": "1" } }' > .claude/settings.json
```

## Customization

After copying, edit the files to reflect:

1. **CLAUDE.md:**
   - Project name and architecture
   - Specific versions (K8s, Terraform, etc.)
   - Team standards and conventions
   - Contacts and escalation

2. **.cursorrules:**
   - Environment-specific rules
   - Additional security restrictions

3. **settings.json:**
   - Allowed/denied commands
   - Enabled MCPs

4. **Subagents:**
   - Adapt available tools
   - Adjust personas for your context

## Tips

1. **Review permissions** in `.claude/settings.json` - adjust for your trust level
2. **Keep CLAUDE.md updated** - it's the project "memory" for the AI
3. **Version these files** - commit to git for the whole team to use
4. **Start with one subagent** - add more as needed
5. **Test in dev environment** - before using in production
