---
name: reviewing-pull-requests
description: Use when reviewing a pull request or Renovate update in this Flux repository, or checking what a change under kubernetes/ affects. Covers finding a dependency's upstream, breaking changes, Renovate's rules here, searching what depends on a change, and what a check proves. references/rendering.md renders and diffs HelmReleases with flate.
---

# Reviewing pull requests in home-ops

Adapted from onedr0p/home-ops@f91afec2
`.agents/skills/reviewing-pull-requests` (#11876 and #11881).

Flux reconciles `kubernetes/` from `main`: a merge rolls out within
minutes. Secrets are ExternalSecrets from 1Password: judge key names and
mappings from the manifests.

## A Renovate update

Judge whether the update is safe to merge: what changed upstream between
the old and new versions, and whether anything in this repository depends
on it. GitHub is read with `gh`; a project's own changelog or
documentation site with `curl`; an image or an OCI chart from its
registry with `fetch_oci`.

### The update

Take the package, versions or digests and `type/*` label from the pull
request; the changed files are the call sites that consume the dependency.

Renovate's body carries a collapsed **Release Notes** section with upstream
excerpts. Read it first. Go upstream when it is missing, truncated or
ambiguous, and always for a major update or a jump over several versions:
read every intermediate release, breaking changes land in the middle. For a
major update, look for a migration or upgrade guide in the project's
documentation at the new tag: the release notes may not link it.

### Finding the upstream

- An image's `org.opencontainers.image.source` label, which `fetch_oci`
  reads from its config, names its source; without one, an image at
  `<registry>/<owner>/<repo>` usually comes from `<owner>/<repo>` on GitHub.
- An image update is checked against the image itself: `fetch_oci` on the
  pinned digest shows its labels, and `org.opencontainers.image.revision`
  names the commit it was built from (on `ghcr.io/home-operations/*`
  images, a `home-operations/containers` commit), to compare with the
  release reviewed here. A new tag or digest without `linux/amd64`, the
  platform of every node, is a finding.
- A chart's source is the `OCIRepository` chart template in the app's
  `helmrelease.yaml` (`spec.chart.spec`): its `url` is the registry path and
  `ref.tag` the version. A path under an
  owner (`oci://<registry>/<owner>/...`) is that owner's chart on GitHub,
  where `Chart.yaml`'s `sources` or `home` confirms the repository;
  `fetch_oci` on the chart's tag reads its config, the `Chart.yaml`,
  without pulling the chart. A path under
  `ghcr.io/home-operations/charts-mirror/<chart>` is a mirror of a chart
  whose project publishes none in OCI form:
  `apps/<chart>/metadata.yaml` in `home-operations/charts-mirror` names the
  upstream Helm repository, and the chart's changelog and releases are in
  that project's own GitHub repository. Chart version and app version
  differ: read the chart's changelog, and the application's too when
  `appVersion` moved.
- A repository that publishes many charts prefixes its release tags with
  the chart name (`<chart>-1.2.3`, not `v1.2.3`). When a release is not
  found, list releases and look for the chart name.
- A digest-only update moved no version: say whether the tag was rebuilt
  (a security rebuild or a `latest`-style pin), and from what: compare the
  old and new digests' `created` and `revision` with `fetch_oci`.
- A release note that says "see #2785" is read with `gh issue view` or
  `gh pr view`, and an issue is taken to the merged PR that closed it
  (`gh pr list -R <repo> --search "#<n>" --state merged`): the PR says what
  changed and in what scope, where the issue and the note may not.
- Release notes can omit security fixes, so read the project's advisories:
  `gh api --paginate repos/<owner>/<repo>/security-advisories`; an empty
  list proves nothing. Name those this update fixes, worst first, with any step
  they ask for, such as rotating a key. One that still affects the new version
  is a finding.

### What breaks

Flag in each release: `BREAKING CHANGE`, `⚠` or `!:` markers; removed or
renamed Helm values, CRD fields, environment variables and flags; a
required Kubernetes, Flux, Talos or kernel version; one-way schema or
data migrations; changed defaults (authentication, storage class, ports,
probes); deprecations that became errors; new required keys with no
default; and label values that changed while the key stayed, or resource
names that dropped or gained a prefix, which break anything selecting on
the old value while a search for the key still matches.

Minor and patch updates carry breaking changes too. "Chart name prefix
removed" is ambiguous between label values and resource names: settle it
from the PR or the template, not the sentence.

An update also moves images that appear nowhere in the diff: a chart or
operator that changes its default images, or stops setting them and
leaves them to another operator's built-in defaults. Name each such image
with its old and new version, read from the chart's or operator's source
at both versions. Nothing here pins them, so Renovate never raises them
and the review is the only place they show. A version a chart sets by
default, such as the image of a workload its operator manages, is the
default in the chart's `values.yaml` at the new tag unless the
HelmRelease values pin it.

A chart whose `Chart.yaml` pins a subchart or operator version is a
pairing: a bump to either side is checked against the other, as with the
rook-ceph chart's bundled ceph-csi-operator and the ceph-csi-drivers chart,
or Envoy Gateway and the Envoy it runs (#2376). Search open pull requests
for the other side, or for one that restarts the same pods, and say which
merges first or whether they belong together.

For an update under `kubernetes/`, render it and search what depends on it
as [a change under `kubernetes/`](#a-change-under-kubernetes) describes. A
breaking change that touches nothing here is not a finding: a checked line
naming the entry and the search that came up empty is enough. Nor are the
queries, labels and layout of a dashboard that upstream publishes, unless a
panel needs a datasource or metric this cluster lacks.

### Renovate's rules

`.renovaterc.json5` is the source for how Renovate treats this update:
its `automerge` rules say whether the PR merges on its own, and such a PR
merges on the required checks, possibly before the review posts
(`automergeType: "pr"`), so the review is read after the merge and a
finding there is a revert candidate, not a block; its `groupName` rules
say which PRs move several packages at once, each of which the review
covers; its labels should agree with the title, where the shared preset
puts `!` on a major update and on a minor one from 0.x.

## A change under `kubernetes/`

When a chart version or a HelmRelease's values change, render the
HelmRelease as `references/rendering.md` describes when `flate` is
available. konflate's comment on the pull request compares both sides:
account for every object it counts as added or removed, which
`/api/prs/<number>/diff` on its host names. kritika cannot reach that: there,
find them in the chart's own changes, and say which you could not. An image it
shows going to `∅` may be a failed render rather than a removal (#2829).

### Exposure here

The question is not whether this repository sets the old thing but whether
anything here depends on it. Search `kubernetes/` for:

- **a label key or value**: whatever selects on it, such as `matchLabels`
  and `selector` fields of monitors, network policies and disruption
  budgets, and label matchers in PromQL rules and dashboards;
- **a resource name**: whatever refers to it, such as route backends,
  cross-namespace DNS (`<name>.<namespace>.svc.cluster.local`), selectors,
  and Flux `dependsOn` and `healthChecks`;
- **a value, flag or CRD field**: the HelmRelease `values`, `valuesFrom`,
  `postRenderers`, kustomize patches, including those the parent
  Kustomization, set in the flux-instance HelmRelease, applies to every
  HelmRelease (`RetryOnFailure`, `crds: CreateReplace`), and the
  custom resources other apps create from the dependency's CRDs
  (`apiVersion: <group>`).

An app configured through its own UI keeps that configuration on its
volume, not in git, so a search of this repository proves nothing about
it: an affected integration or setting there is one the review could not
verify.

Before prescribing a rename or a new value, confirm it from the upstream
PR's diff or from the chart's template at the new tag, read raw with
`gh api -H "Accept: application/vnd.github.raw+json" repos/<owner>/<repo>/contents/<path>?ref=<tag>`.
Without that, make it a check to do after the merge rather than an edit; a
wrong edit that gets applied is worse than none.

A finding anchors to the changed line in the diff; name the dependent
file and line in its explanation.

## What a check proves

- Write an inference out, and only one the evidence carries. A render of
  the new chart that succeeded proves the tag exists, not that every value
  still works: many charts ignore a key they no longer know. A default the
  release changes to a value this repository already sets explicitly
  changes nothing here; a prerequisite that comes with it, such as a kernel
  or Kubernetes version, is checked on its own.
- A version requirement is checked against the version this repository
  targets, read from where it pins it. A target in git is not proof that
  a rollout reached every node: say that the line rests on the target.
- A check proves only the steps that ran. Chart Verify's Signatures job
  skips a pull request that changes no chart source, so it passes a cosign
  update without trying it: name what the new version has not run on.
- Put the evidence in the claim: the value found and the file it came
  from, or the source that says so. "`auth.enabled: true` already set in
  the HelmRelease values" carries its proof; "auth checked" does not.
- What the repository cannot show is not a check: say what could not be
  verified and what to look at after the merge.

## In kritika

The take carries what merging sets off, where the evidence establishes
it, and at most one concrete check; the summary has no other place for
it.

Here, prefer what an operator rolls: a CloudNativePG image change restarts
every instance of each cluster that uses it, and an operator update restarts
every instance. Read a restart from the pod template's annotations
in the render, not from whether the configuration's data changed: CoreDNS
rolled on a `helm.sh/chart` label alone, through its `checksum/config`
(#2457). Name a CRD, schema or data change that a revert does not undo.
Flux retries a failed upgrade and never rolls it back; an object only that
upgrade created, such as a route, can stay after a revert. Flag an upgrade
if the previous release cannot run against the migrated data.
The one check exercises the changed path, not pod readiness.

The checked lines are at most ten, of 200 bytes each. Within them, cover
the release notes' breaking changes and upgrade steps, grouping entries
that share a reason, and make a material problem a finding. A search that
found nothing goes in a checked line, never the take.

The scorer reads the checked lines, and a release-note entry no line covers
lowers the score.
