# Contributing

Verified 2026-10-05 against the repository at `main`.

Read [ARCHITECTURE.md](ARCHITECTURE.md) first; it also says what CI proves.
Agents follow [AGENTS.md](AGENTS.md) for boundaries and routing. Compare with
other clusters through the [peers catalogue](docs/peers.md).

## Validate locally

Verified 2026-12-09 with flate 0.8.2; not against the live cluster.

Run the smallest set of checks that matches the change, read what they print,
and report what they did not prove. Use the pinned tools through `mise exec`.

| Change                         | Run                                                                                               | Proves                                                                 | Does not prove                                                |
| ------------------------------ | ------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------- | ------------------------------------------------------------- |
| App manifests                  | Kustomize build and flate test; image comparison when images may change                           | The app builds, the tree renders, and which images are new             | See [what a local render proves](#what-a-local-render-proves) |
| Chart or operator upgrades     | As for app manifests, plus the [CRD upgrade checks](docs/policy/decisions.md#crd-upgrades)        | The rendered change, including hooks and templates you inspected       | That APIs supplied by bootstrap match the new chart           |
| Workflows, CI scripts, tooling | Formatting, actionlint, zizmor, ShellCheck and the chart fixtures; read the changed Actions logic | Syntax, known workflow risks and script behaviour on the offline cases | Behaviour on GitHub's runners, with real tokens and events    |
| Storage                        | The [restore evidence](.agents/skills/restore-data/SKILL.md) relevant to the risk                 | What that evidence exercised                                           | Anything it did not exercise                                  |
| Docs                           | Formatting; run every changed command or procedure                                                | Format, and the commands you ran                                       | Links and prose: Lint checks neither                          |

The first four commands are CI's Lint job, the fifth its Fixtures job and
the last its Flate job:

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
# Every Kustomization and HelmRelease renders
mise exec -- flate test
```

Run flate through `mise exec`: `.mise/config.toml` sets `FLATE_PATH` and
`FLATE_DISABLE_CHART_DIGEST_TRACKING`, so the tree renders from its entry
point and chart versions render as the cluster applies them.

Keep `flate test` full-tree: adding `--base` switches it to changed-only mode.

Image comparison needs a base revision. Run flate base comparisons from a plain
clone of the committed candidate, made with `git clone --no-local`, and replace
`origin/main` with the reviewed base:

```bash
# Images the candidate adds relative to the base; [] means none
mise exec -- flate diff images -p ./kubernetes/apps --base origin/main -o json
```

### What a local render proves

flate renders the working tree without a cluster
([behaviour and limits](https://redirect.github.com/home-operations/flate/blob/618e44b5785f81a16f64217f0323f0934d638580/README.md#differences-from-a-live-cluster)).
Read the rendered objects, the base and the warnings, not only the pass count.
A clean run does not cover:

- substitution values flate cannot read, held only in the live cluster or
  SOPS-encrypted: a variable takes its default or renders empty, or stays
  literal when nothing its Kustomization substitutes is readable, with an
  `UnresolvedSubstitution` warning;
- SOPS-encrypted keys, which flate treats as missing even when their Secret
  or ConfigMap is present;
- Secrets and CRDs, which are left out of the output by default;
- chart signatures, decryption, admission or runtime health.

Server dry-run tests admission, not runtime success. Follow
[access](docs/operations/access.md) to choose the identity, and confirm the
tunnel and the response succeeded before trusting the result.

### Changing CI scripts and tooling

CI scripts are bash with `set -euo pipefail`. Call external tools through the
script's `tool` wrapper, so the fixtures can substitute stand-ins, and keep the
scripts clean under ShellCheck at warning level. Run the chart fixtures when
changing those scripts or their messages. After labelling a pull request
`verify/declared`, push a fresh commit, because a rerun of an old job keeps its
original labels.

Operator workflows are mise tasks, shaped like onedr0p's: a `mise.toml` in
`talos/`, `bootstrap/` and `kubernetes/`, with shared helpers and the
environment in `.mise/config.toml`.

The listed tasks that apply to, reboot, upgrade, shut down or reset a node,
`//bootstrap:cluster`, and the two that replace an administrative credential
keep `confirm` with `default = "no"`, which fails where nobody can answer.
That is not a guarantee: `--yes` and `MISE_YES` skip every prompt, the hidden
bootstrap stages run unprompted when called directly (`//bootstrap:nodes`
applies configuration to every node), and the enter hook replaces the
read-only token without asking. The confirmed tasks and the bootstrap stages
share one lock, so a second one fails while the first runs. The lock covers
one machine and gates no health: check recovery before the next disruption.

Lint's ShellCheck does not read inline task scripts: after changing one, run
`mise tasks validate` in its directory and read `mise tasks info <task>`. Keep
tool pins and the lock file coherent, and keep credentials and workstation
preferences out of mise configuration.

## Write for the record

Write architecture and procedures for a competent operator new to this
repository; agent-only instructions need direct, unambiguous rules.

### Ownership

[Standing decisions](docs/policy/decisions.md) hold decisions and brief
reasons; approved PRs carry change rationale. No new numbered ADRs.
[AGENTS](AGENTS.md) owns change control, and [docs/README](docs/README.md)
retrieves retired history.

Issues hold decisions and tracking. Check for an existing tracker; a small
issue needs a paragraph and closing condition. Use `.github/ISSUE_TEMPLATE/`
for larger work, removing unused sections. Settle owner decisions before
drafting. Include a rollout runbook when reconciliation alone cannot deliver
the change; maintenance approval follows its
[skill](.agents/skills/maintenance-window/SKILL.md).

### Evidence and review

Lead with the trigger, change, reasons, checks, results and limits. Name actors,
define terms and keep names consistent. Verify numbers and cited sources this
session; label unchecked outcomes and narrow weak claims to evidence. Explain
peer reasoning locally, name post-merge checks and state remaining limits.

Separate editorial review is warranted when a false claim would be costly
(irreversible work, credentials, auth, storage or pre-merge uncertainty).
Supply changed files and diff; record findings, time and tokens, distinguishing
preferences. Requested technical reviews still follow their own scope.
[kritika](docs/policy/decisions.md#renovate-review) is the default review on
the version bump's own PR.

Before a human-controlled merge, read that review; if it is missing, malformed
or unavailable, inspect the change by hand or rerun the review. Act on its
blockers, and correct a recurring mismatch with its rules through deliberate
repository policy. Preserve PR automerge's
[source configuration](.renovaterc.json5) and the
[companion-commit protection](AGENTS.md#working-here).

### Publication and maintenance

Post only when authorised. Settle the branch name first; order dependent
artifacts so links resolve. Link umbrella children as native sub-issues.
Keep the PR body current as scope/evidence changes and before merge; it owns
the rationale under the title-only squash convention. Comments carry substantive
evidence, at most one per milestone; correct errors in place. Create durable
follow-up issues or umbrella rows before closing their source issue.

Follow [public-safety rules](AGENTS.md#treat-this-repository-as-public).
Use categories, not sensitive values; a published leak needs deletion and
reposting. Keep audit topology private and findings where the driving issue
requires. No ceremonial headings, emoji, AI attribution or celebratory endings.
Wrap repository prose at 80 columns; public discussion uses one line per
paragraph. Link other repositories through `https://redirect.github.com/...`
to avoid upstream cross-reference events.

## Keep documents true

A leaf does one job in about 800 words or fewer and opens with a line saying
when it was last verified and against what. ARCHITECTURE.md and
policy/decisions.md are exempt from the leaf budget; the former is the one
mandatory read, the latter a register whose entries are the unit, each under
about 300 words. Each week an agent re-verifies one document against the
cluster, then updates that line or corrects the document. Instructions and
operating limits belong in documents; lessons and incident narrative do not.

A register a command can regenerate is that command plus a link, never a
maintained table. A register that records decisions is maintained by hand
under `docs/policy/`, each entry dated and linked by its anchor.
