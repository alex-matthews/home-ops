# Rendering a HelmRelease with flate

When a chart version or a HelmRelease's values change, render it with this
repository's values from the repository root: apps read ExternalArtifacts
published in `flux-system`, so a namespace's directory does not render alone.
`--disable-chart-digest-tracking` matches how Flux runs here, so chart
versions render without a digest suffix.

With git history, diff the tree against the base, which flate renders from
that revision's Git objects; it renders only what the change reaches:

```
flate diff all --base origin/main --path kubernetes/apps --disable-chart-digest-tracking --no-progress -o diff
```

Without history, as in kritika's checkout, build the head's namespace,
which takes several times the memory of one release:

```
flate build all -n <namespace> --path kubernetes/apps --disable-chart-digest-tracking --no-progress
```

If the checkout lacks Secret inputs, add `--allow-missing-kinds Secret`; the
output is partial, and a failed root build leaves out its parent patches.

Do not narrow either to `hr`, a release name or, for the diff, a namespace:
as of flate 0.8.2 those selections miss every HelmRelease behind an
ExternalArtifact. `build hr` fails with `no HelmRelease named`; `diff hr` and
`diff all -n` print nothing and exit 0
([flate #1771](https://redirect.github.com/home-operations/flate/issues/1771)).

The exit status covers everything rendered, not one release. Only a failure
the change caused is a finding on the changed line: a value the chart's
schema rejects, a template that errors on this repository's values. A
failed input the change does not touch, which the `✗` lines name, or a
source flate failed to fetch, says nothing about the change.

A render that succeeds is an offline approximation of what the cluster applies:
CRDs and Secrets are left out, and templates that branch on Kubernetes
capabilities see flate's bundled version, not the cluster's. Within that, take
the label values, resource names and ports the search for dependents needs from
the render rather than from a reading of the template. When the whole output is
too long, narrow a build with `--only-kinds <kind>` or filter the rendered
YAML. Where only the head renders, what the base produced is read upstream, or
from the names this repository already refers to.
