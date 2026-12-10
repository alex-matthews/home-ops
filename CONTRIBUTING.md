# Contributing

Read [ARCHITECTURE.md](ARCHITECTURE.md) first; it also says what CI proves.
Agents follow [AGENTS.md](AGENTS.md) for boundaries and routing.

## Validate locally

Run the smallest set of checks that matches the change, read what they print,
and report what they did not prove. Use the pinned tools through `mise exec`.

For a chart or operator upgrade, add the
[CRD upgrade checks](docs/policy/decisions.md#crd-upgrades); for storage, the
[restore evidence](.agents/skills/restore-data/SKILL.md) relevant to the risk;
for docs, run every changed command, because Lint checks neither links nor
prose.

The first four commands are CI's Lint job, the fifth its Fixtures job and
the seventh its Flate job:

```bash
# Formatting of JSON, TOML, YAML and Markdown; SOPS files are never reformatted
mise exec --no-deps -- oxfmt --check . '!**/*.sops.yaml' '!**/*.sops.yml'
# Workflow syntax and expressions
mise exec --no-deps -- actionlint
# Workflow security audits that need no network
mise exec --no-deps -- zizmor --offline .github/workflows
# Shell scripts and the fixture stand-in, at warning level
git ls-files -z -- '*.sh' .github/tests/chart-signing/bin/yq | xargs -0 mise exec --no-deps -- shellcheck -S warning --
# Chart Verify's scripts against their offline cases
.github/tests/chart-signing/run.sh
# One app's own resources; its components and parent patches are not applied
mise exec -- kubectl kustomize kubernetes/apps/<namespace>/<app>/app
# Every Kustomization and HelmRelease renders; --base would render only what changed
mise exec -- flate test
# Added images from a plain `git clone --no-local` of the candidate.
# Replace origin/main with the exact reviewed base SHA. [] means no additions.
mise exec -- flate diff images -p ./kubernetes/apps --base origin/main -o json
```

Run flate through `mise exec` so `.mise/config.toml` supplies the Flux entry
path and matches the helm-controller's chart digest tracking setting.

### What a local render proves

flate renders the working tree without a cluster
([behaviour and limits](https://redirect.github.com/home-operations/flate/blob/618e44b5785f81a16f64217f0323f0934d638580/README.md#differences-from-a-live-cluster)).
Check the output and warnings for missing Kustomize substitutions and omitted
Helm values. flate treats cluster-only and SOPS-encrypted inputs as missing
and omits Secrets and CRDs by default. Chart signatures, decryption and runtime
health need their own checks. For admission, use server dry-run with the
identity described in [access](docs/operations/access.md).

### Changing CI scripts and tooling

CI scripts are bash with `set -euo pipefail`, clean under ShellCheck at
warning level, and call tools through their `tool` wrapper so the fixtures can
substitute stand-ins. After labelling a pull request `verify/declared`, push a
fresh commit: a rerun of an old job keeps its original labels.

Operator workflows are mise tasks, shaped like onedr0p's: a `mise.toml` in
`talos/`, `bootstrap/` and `kubernetes/`, with shared helpers and the
environment in `.mise/config.toml`. A task that disrupts a node, bootstraps
the cluster or renews the talosconfig asks first, defaulting to no, and takes
one shared lock, so a second fails while the first runs. Neither is a
guarantee: `--yes` and `MISE_YES` skip the prompt, the hidden bootstrap stages
and the enter hook's token refresh never ask, and the lock gates no health.
Lint's ShellCheck does not read task scripts: after changing one, run
`mise tasks validate` in that project's directory (`talos/`, `bootstrap/` or
`kubernetes/`). Keep tool pins and the lock file coherent, and keep credentials
and workstation preferences out of mise configuration.

## Write for the record

Write architecture and procedures for a competent operator new to this
repository; agent-only instructions need direct, unambiguous rules.

### Ownership

[Standing decisions](docs/policy/decisions.md) hold decisions and brief
reasons; approved PRs carry change rationale. No new numbered ADRs.
[AGENTS](AGENTS.md) owns change control and says how to read retired
documents from Git history.

Issues hold decisions and tracking. Check for an existing tracker; a small
issue needs a paragraph and closing condition. Settle owner decisions before
drafting. Include a rollout runbook when reconciliation alone cannot deliver
the change; maintenance approval follows its
[skill](.agents/skills/maintenance-window/SKILL.md).

### Evidence and review

Lead with the trigger, change, reasons, checks, results and limits. Name
actors, define terms and keep names consistent. Verify numbers and cited
sources this session; label unchecked outcomes and narrow weak claims to
evidence. Explain peer reasoning locally, name post-merge checks and state
remaining limits.

Separate editorial review is warranted when a false claim would be costly
(irreversible work, credentials, auth, storage or pre-merge uncertainty).
Supply changed files and diff; record findings, time and tokens,
distinguishing preferences. Requested technical reviews still follow their
own scope. [kritika](docs/policy/decisions.md#renovate-review) reviews PRs
from this repository, including Renovate updates, but not PRs from forks.

Before a human-controlled merge, read the review. If it is missing,
malformed or unavailable, rerun it or leave manual review and the merge
to a human maintainer. Act on its blockers, and correct a recurring
mismatch with its rules through deliberate repository policy. For PRs that
Renovate automerges, read the review after merge and treat blockers as
candidates for reverting the update. Preserve PR automerge's
[source configuration](.renovaterc.json5) and the
[companion-commit protection](AGENTS.md#working-here).

### Publication and maintenance

Post only when authorised. Settle the branch name first; order dependent
artifacts so links resolve. Link umbrella children as native sub-issues.
Keep the PR body current as scope/evidence changes and before merge; it owns
the rationale under the title-only squash convention. Comments carry
substantive evidence, at most one per milestone; correct errors in place.
Create durable follow-up issues or umbrella rows before closing their source
issue.

Follow [public-safety rules](AGENTS.md#treat-this-repository-as-public).
Use categories, not sensitive values; a published leak needs deletion and
reposting. Keep audit topology private and findings where the driving issue
requires. No ceremonial headings, emoji, AI attribution or celebratory
endings. Wrap repository prose at 80 columns; public discussion uses one
line per paragraph. Link other repositories through
`https://redirect.github.com/...` to avoid upstream cross-reference events.
