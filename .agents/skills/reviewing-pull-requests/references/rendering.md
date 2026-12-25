# Rendering a HelmRelease with flate

When a chart version or a HelmRelease's values change, render it with this
repository's values from the repository root: apps read ExternalArtifacts
published in `flux-system`, so a namespace's directory does not render alone.
`--disable-chart-digest-tracking` matches how Flux runs here, so chart
versions render without a digest suffix.

With git history, diff the tree against the base, which flate renders from
that revision's Git objects; it renders only what the change reaches:

```
flate diff all --base origin/main --path kubernetes/apps --disable-chart-digest-tracking --skip-kinds Secret --no-progress -o diff
```

Without `--skip-kinds Secret`, flate leaves out CRDs too. The diff hides
changes to `helm.sh/chart`, `checksum/` and version labels, which can restart
pods: add `--strip-attr none` to see them. Never narrow a diff to `hr`, a
release name or a namespace, and check an empty one against konflate's comment:
as of flate 0.8.3 either can print nothing and exit 0 for a real change. When a
full diff does, run `flate test --path kubernetes/apps`: without a `✓` on its
own row, the release did not render.

Without history, as in kritika's checkout, build the release at the head:

```
flate build hr <name> -n <namespace> --path kubernetes/apps --disable-chart-digest-tracking --no-progress
```

`no HelmRelease named` means a wrong name or, when stderr has `✗` lines, a
failed input. For several releases, use `build all -n <namespace>`: it takes
four times the memory, and for a namespace that does not exist prints nothing
and exits 0. Its HelmReleases lack the parent patches, which only a build of
the whole tree applies, if its root renders.

If the checkout lacks Secret inputs, add `--allow-missing-kinds Secret`;
`${VAR}` references may then stay unsubstituted.

The exit status covers the selection and what it depends on. Only a failure
the change caused is a finding on the changed line: a value the chart's
schema rejects, a template that errors on this repository's values. A failed
input the change does not touch, which the `✗` lines name, or a source flate
failed to fetch, says nothing about the change.

A render that succeeds is an offline approximation of what the cluster applies:
Secrets and, in a build, CRDs are left out, and templates that branch on
Kubernetes capabilities see flate's bundled version, not the cluster's. Within
that, take the label values, resource names and ports the search for dependents
needs from the render, not from the template. When the output is too long,
narrow a build with `--only-kinds <kind>`; `CustomResourceDefinition` shows a
chart's CRDs. Where only the head renders, what the base produced is read
upstream, or from the names this repository already refers to.
