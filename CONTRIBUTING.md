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
# Images the candidate adds relative to the base, from a `git clone --no-local` of it; [] means none
mise exec -- flate diff images -p ./kubernetes/apps --base origin/main -o json
```

Run flate through `mise exec`: `.mise/config.toml` sets its path and chart
digest setting, so renders match what the cluster applies.

### What a local render proves

flate renders the working tree without a cluster
([behaviour and limits](https://redirect.github.com/home-operations/flate/blob/618e44b5785f81a16f64217f0323f0934d638580/README.md#differences-from-a-live-cluster)).
Read the rendered objects and the warnings, not only the pass count. A clean
run does not cover values held only in the cluster or SOPS-encrypted, which
render as a default, empty or literal with an `UnresolvedSubstitution`
warning; Secrets and CRDs, left out by default; or chart signatures,
decryption, admission and runtime health. Server dry-run tests admission, not
runtime success; choose the identity as [access](docs/operations/access.md)
describes.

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

