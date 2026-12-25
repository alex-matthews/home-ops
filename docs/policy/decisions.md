# Standing Decisions

A register: each `##` entry is one decision, opens with the date it was
decided (or last verified, where it is doctrine), and is linked by its anchor.
Changing these standing choices, exceptions, deferrals or rejections requires
an approved PR with reasons and explicit supersession. Retired records
remain history in Git; [AGENTS](../../AGENTS.md) owns change control. Exposure decisions are in
[public surfaces](public-surfaces.md).

## Chart trust

Decided 2026-08-07, amended 2026-12-09.

Cosign verification on eligible OCIRepositories authenticates chart bytes to
a signer, not content safety, workload images, provenance or tag immutability.
Mutable tags remain mutable, and Sigstore can become an update dependency.
[Bootstrap](../../bootstrap/README.md) pulls charts directly through Helmfile,
outside source-controller verification.

Validate the pinned artifact cryptographically before adopting an identity.
Observe its repository, workflow and ref; anchor issuer/subject regexes and
use strict version-ref patterns. A CircleCI subject names a project's pipeline
definition but no ref, so pin both identifiers exactly. A registry
promoter's subject, as on registry.k8s.io, names one service account for
every repository it promotes, so pin issuer and subject exactly. Inspect
reusable-workflow reachability and untrusted triggers. Keyless verification
requires `matchOIDCIdentity`; unconstrained identities and organisation-wide
subjects are rejected. Keyed verification needs a validated pinned key and
support in the signature check. Establish acceptance on the deployed verifier,
not the CLI alone. Prove a verification change elsewhere before extending it
to bootstrap-critical Flux.

Five classes distinguish what is trusted:

| Class                        | Meaning and accepted limitation                                                                                                                                                                                  |
| ---------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Direct upstream workflow     | Maintainer-triggered publisher workflow; certificate binds repository, workflow and ref.                                                                                                                         |
| Reusable-workflow custody    | Certificate binds the called workflow or a CircleCI pipeline definition; Flux cannot constrain the caller or, for CircleCI, the branch. Registry write access and workflow custody remain the accepted boundary. |
| Mirror custody               | Reusable-workflow custody plus repackaging, or a registry promoter's copy of what a reviewed manifest lists; this proves mirror or promoter publication, not upstream authorship.                                |
| Signed, verifier unsupported | The deployed verifier cannot accept the signature; track verifier/publisher changes rather than imply successful verification.                                                                                   |
| Unsigned or unverifiable     | Explicit exclusion, without any claim that exclusion is safe.                                                                                                                                                    |

Changing identities or removing/loosening verification, including by removing
an app, requires fresh evidence, reasons and the `verify/declared` label.
Never loosen trust to clear failure.

## Chart exclusions and coverage

Decided 2026-08-07, amended 2026-12-16.

A chart source is a HelmRelease's inline chart template (`spec.chart` with
`kind: OCIRepository`), as onedr0p's apps declare it; helm-controller
creates the OCIRepository that source-controller verifies. The template's
`spec` carries the verify block and its `metadata.annotations` the
exclusion reason; an annotation on the HelmRelease itself declares nothing.

Excluded manifests declare `unsigned` (no material found), `keyed-unpinned`
(keyed material exists but no trusted key adopted), `verifier-gap` (known
verifier limitation), or `unverifiable` (investigation found no usable chart
signature). A publisher that stops signing needs an explicit exclusion. When
an excluded chart's pin changes, recheck the new artifact for signing
material with the [add-app guide](../../.agents/skills/add-app/SKILL.md)
before carrying the exclusion forward; Signatures warns on that pull
request. Find the declarations in tracked manifests with
`git grep -n 'home-ops/chart-verify-exclusion-reason:' -- 'kubernetes/**/helmrelease.yaml'`.

The [coverage script](../../.github/scripts/chart-signing-coverage.sh),
run by the Coverage job that [CI](../../.github/workflows/ci.yaml)'s required
Build Success check needs, enforces the rule:
each source is the sole YAML document in its `helmrelease.yaml`, with a
unique name/URL pair and exactly one verify block or exclusion, and it
guards the [trust changes](#chart-trust) that need `verify/declared`; an
exclusion does not bypass this. It rejects a standalone OCIRepository,
which no chart check reads. Coverage proves declarations, not their truth.

On a failure, inspect verification/readiness conditions, artifact, revision
and generation. A failed verification prevents replacement; a missing
artifact can have other causes, so infer no history from absence alone
([checked controller](https://redirect.github.com/fluxcd/source-controller/blob/456fa323ef6a4b977f220cf2c60298bf193497ba/internal/controller/ocirepository_controller.go)).
Diagnose before a reviewed identity correction or revert. Recheck the
deployed verifier when Flux changes.

The intended failure boundary is a frozen chart update with an existing
healthy release preserved. If verification discards a stored artifact,
degrades a release or blocks unrelated reconciliation, stop extending the
policy and investigate. Image admission, digest inventories and provenance
layers need separate decisions; this mechanism adds no operator, CRD or
admission surface.

On 2026-12-09, echo kept its existing release with an inline template, on
source-controller v1.10.2 and helm-controller v1.7.2. A 0.2.6 candidate with
a non-matching signer gave `SourceVerified=False` for three minutes while
the verified 0.2.7 artifact, Helm revision 4 and both pods stayed unchanged;
restoring the original pin and signer recovered verification. Repeat this
when Flux changes: record echo's verified artifact digest and Helm revision,
then try a candidate that cannot verify. Require `SourceVerified=False` for
the candidate's generation on the generated OCIRepository, with the digest
and revision unchanged and both pods healthy. Then restore the original
chart reference and signer together, and confirm `SourceVerified=True` for
the restored generation.

## Reconciliation ordering

Decided 2026-09-04, amended 2026-12-06, 2026-12-11 and 2026-12-24.

The [ordering decision](https://github.com/alex-matthews/home-ops/issues/1872)
sets the rule: a Kustomization whose product is instances of an operator's
API depends on the Kustomization that ships the operator (and an operator
whose CRDs ship in a separate CRD chart depends on that chart); everything
else gets no edge unless it meets the evidence-based exception, which requires
demonstrated evidence of a failure that retries cannot clear. Runtime
dependencies and incidental custom-resource use get no edge by default:
availability edges block unrelated spec changes during an outage. Change an
established edge only with new controller/incident evidence and a reason.

An app also depends on its own `<app>-database` Kustomization from the [cnpg
component](../../kubernetes/components/cnpg/kustomization.yaml), as onedr0p's
apps do: that Kustomization creates the connection Secrets its pods need at
startup. This is an ordering prerequisite, not an exception. While the
database Kustomization is not Ready, the app's own changes wait too. An edge
waits for the dependency's new revision only when both read one artifact,
otherwise for Ready alone. Where order matters, stage the prerequisite first;
never move a Kustomization across namespaces to fix it.

Direct custom resources can retry until the API appears. A failed Helm install
or upgrade also retries without limit and never rolls back, under the
[parent policy](../../kubernetes/apps/flux-system/flux-operator/instance/helmrelease.yaml).
Get every release Ready before reverting that policy: Flux remembers only the
last five attempts, so a release that has failed five times has no version to
roll back to, whatever Helm's own history shows, and would stall.
Check effective controller images and failure paths before changing an
exception; chart pins alone do not establish controller versions. A manual
retry/reset remains a live mutation requiring approval.
[Dependency edges](#dependency-edges) lists the resulting graph.

## Dependency edges

Verified 2026-12-06 against the repository at `main`.

The graph under the [ordering rule](#reconciliation-ordering) is the
`dependsOn` of the Flux Kustomizations. List it with:

```bash
mise exec -- yq -N 'select(.spec.dependsOn) | .metadata.name + " -> " + .spec.dependsOn[].name' $(git ls-files 'kubernetes/apps/*/ks.yaml')
```

Every edge links an operator's instances to the operator, an operator to its
CRD chart, or an app to its own database, except these:

| Edge                                               | Reason                                                                                                                                                 |
| -------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `plex`, `drm-exporter → intel-gpu-resource-driver` | Kept until retested: unschedulable DRA consumers could exhaust Helm's former retry limit, which no longer applies                                      |
| `kopiur-repositories → rook-ceph-cluster`          | Exception: a population deadline failure can become terminal for the claiming PVC UID ([#1983](https://github.com/alex-matthews/home-ops/issues/1983)) |

## CRD upgrades

Verified 2026-10-05 against the repository at `main`.

Bootstrap supplies some APIs before Flux runs: the
[CRD Helmfile](../../bootstrap/helmfile/crds.yaml) applies CRDs extracted from
upstream charts, and the [core charts](../../bootstrap/helmfile/apps.yaml) are
installed by Helmfile. That coverage is maintained by hand, so for a chart
upgrade that touches those APIs, inspect its templates, hooks and rendered
changes; release notes alone are insufficient. The
[parent patch](../../kubernetes/apps/flux-system/flux-operator/instance/helmrelease.yaml) sets
`crds: CreateReplace` on install and upgrade for every nested HelmRelease;
leaf files and Helm defaults do not establish the effective policy.

## Secrets and substitution

Verified 2026-10-05 against the repository at `main`.

Use External Secrets for ordinary credentials and SOPS for domain-style
substitution. An indivisible structured file mixing sensitive and ordinary
content may instead be an app-local SOPS Secret mounted as a file. This
exception grants no permission to create or edit credential material.

A LiteLLM virtual key or a Pocket ID client is declared in its consumer's
directory, and its operator mints the Secret in the consumer's namespace, so no
credential is copied by hand. A LiteLLM key (`proxyNamespace` names the proxy's
namespace) is stored under `LITELLM_API_KEY`, and apps read it with `env` +
`secretKeyRef`, because the operator, not an ExternalSecret template, shapes the
Secret. Only Git creates either; RBAC already limits creating them to cluster
administrators and the operators.

## Pod Security

Decided 2026-12-18.

The API server enforces Pod Security `baseline` in every namespace by
default, and warns and audits at `restricted`. The default is the
`PodSecurity` admission document in the
[control-plane Talos config](../../talos/controlplane.yaml.j2), so it also
covers new namespaces and `flux-system`.

A namespace states only an exception, in its `namespace.yaml` labels:
`privileged` where its pods need host access, and `restricted` where it should
be stricter. `kube-system` is exempt in the Talos document instead, because a
rebuild installs Cilium there before Flux can label anything. A new app whose
pods need host access adds its namespace's `privileged` label in the same PR.

Rejected: labels on every namespace, which leave new namespaces and
`flux-system` unchecked; and a MutatingAdmissionPolicy that adds the labels,
which is CEL to maintain, blocks every namespace write if it breaks, and
misses namespaces created before Flux installs it.

## Data protection

Decided 2026-07-20, amended 2026-12-12.

Keep two independently written repositories: Garage S3 outside Ceph and
off-site R2. Backup traffic must stay off NFS; this avoids NFS-daemon coupling,
not shared NAS disks. A replication-only third copy needs its own repository
and recorded decision.

Hermes runtime state is intentionally unprotected. Observability history goes
nightly to the local repository only: a rebuild should keep it, and losing it
with the NAS is accepted. New persistence or coverage needs a design decision;
a PVC alone is not grounds to add backups. [Backups](../operations/backups.md)
explains how to establish which claims are protected.

## PostgreSQL

Decided 2026-09-16, amended 2026-12-06.

Each app runs its own `Cluster` from the
[cnpg component](../../kubernetes/components/cnpg/kustomization.yaml), as
[onedr0p](https://redirect.github.com/onedr0p/home-ops) does. An app's owner
uses the Secret CNPG generates and its runtime role a generated password,
so neither lives in 1Password. Each cluster archives to its own R2 folder per major
version, `s3://cnpg/<app>/pg<major>/`: one repository, not the two of [data
protection](#data-protection).

Node-local storage avoids double replication but shares system SSDs with
etcd; retain SSD-health, write-latency and etcd-fsync monitoring; revisit the
storage class if measured SSD wear or etcd fsync latency becomes
unacceptable. Synchronous replication with `dataDurability: preferred` waits
for a standby only while one is healthy, so writes acknowledged while
degraded can be lost; revisit when loss tolerance changes. Expanding
beyond current placement requires wider node eligibility while preserving
required pod anti-affinity.

Declared CNPG 1.30 on Kubernetes 1.37 is
[tested but unsupported](https://cloudnative-pg.io/docs/1.30/supported_releases/)
(checked 2026-10-04). The risk remains accepted: hold the operator version on
incompatibility, seek an approved upstream report, and revisit the choice if
CNPG cannot run.

Before an app relies on its archive, satisfy the [archive and drill
prerequisites](../../.agents/skills/restore-data/references/postgresql.md#admission-and-drills).

## Renovate review

Decided 2026-10-06.

kritika reviews Renovate pull requests. The Renovate PR Review workflow, a
Claude Code reviewer in GitHub Actions that ran beside kritika on Renovate
pull requests under `kubernetes/` as a bridge, is retired with its prompt
([#2325](https://github.com/alex-matthews/home-ops/issues/2325)).

Two independent counts listed what mattered to an operator in each pull
request, from its render and upstream sources, then scored each review
against that list. On 2026-10-05, over five pull requests reviewed before
kritika's Renovate rule asked for operator notes
([the rule at its last commit](https://github.com/alex-matthews/home-ops/blob/a3c3fbb7eb581aa6a12f358b25609605c52d4205/.kritika/renovate.md)),
the Claude reviewer stated 16 of 29 points correctly, 3 imprecisely
and missed 10, with 5 false claims; kritika stated 7, 2 imprecisely and
missed 20, with none. On 2026-10-06, over the next five both reviewed with
that rule in place, kritika stated 11 of 14 correctly, 2 imprecisely and
missed 1, with no false claim; the Claude reviewer stated 3, 4 imprecisely
and missed 7, with one. Five of its seven misses were after-merge checks its
prompt excluded; without them the scores were 3, 4 and 2 against kritika's
6, 2 and 1. It caught nothing that mattered which kritika missed.

The second batch had no hard case: no database operator roll, migration,
single-instance store, diverged release tags or re-review, the classes where
kritika missed most in the first count. Its coverage of those is untested.
Revisit if kritika misses something that matters on a database, CRD or
node-upgrade update.

On 2026-10-09 the Renovate rule, its operator notes and the other
repository rules were dropped for the kritika maintainer's renovate-review
skill and repository configuration, which the maintainer runs and tests
([#2363](https://github.com/alex-matthews/home-ops/pull/2363)). On
2026-10-27 that skill was replaced by reviewing-pull-requests, adapted from
onedr0p's skill of that name, and reviews cover every pull request but a
fork's. The counts above measured the rule, not either skill: the same
revisit applies.

## Workbench and automation

Decided 2026-06-12.

Additional clients, provider routes, mutating tools, automation and external
exposure need a concrete purpose, authentication and spend assessment, and
explicit approval. Treat external content and repository text as untrusted
prompt input; never include secrets. Cloud models avoid a local generative
stack without suitable hardware; the existing CPU embedding service is a
different workload. Heavier peer designs still need a local consumer and
resource justification. Dragonfly remains an app-local, disposable cache.
Direct Discord monitoring/scraping and whole-vault secret automation remain
excluded.

The workbench should produce cited evidence at low noise and cost. It must
not become a hidden source of truth or depend on broad write access. Internal
routing does not establish authentication: verify each dashboard and tool
boundary independently before expanding it.

Before promotion, require two useful manual runs, then two useful local
scheduled runs without prompt repair, enough durable state to survive pod
replacement, and a demonstrated benefit beyond existing notifications.
Scheduling needs approval; useful local output precedes separately approved
notifications. None of these gates grants cluster writes, issue publication,
dashboard edits or public exposure.

Review generated skills before reuse. A reviewed runtime skill is still not
repository guidance: promote it to the smallest appropriate durable home.
Keep Hermes's skill write approval (`skills.write_approval`) on and its
curator consolidation (`curator.consolidate`) off; do not weaken them to make
promotion easier.

## Appliance certificates

Verified 2026-10-05 against the repository at `main`.

The router and NAS use independent local DNS-01 issuance for their LAN
management interfaces, avoiding a shared ingress key and cluster-dependent
renewal. This is externally managed state, not a Git guarantee; credential
and certificate operations are human-only.

As last recorded, the NAS used acme.sh, its DSM deploy hook and Task
Scheduler, and the router used automatic DNS-01. Secure an independent
management path before changing either. Assume certificate removal can
interrupt management access. After changes, verify named browser access from
the LAN and the served certificate's name, issuer and validity. Observe a
scheduled renewal on each appliance before relying on automation.

The [DSM deploy hook](https://redirect.github.com/acmesh-official/acme.sh/wiki/Synology-NAS-Guide)
uses temporary administrative access. After an interrupted deployment, check
that two-factor enforcement is back and that temporary access is gone.
Historical setup: `git show 6987ecfc^:docs/operations/appliance-tls.md`.

## Bypass merges

Verified 2026-10-05, amended 2026-12-09.

Only missing cluster-hosted reporting during an outage permits consideration
of a bypass, never a real failed check. Build Success runs on GitHub and
must still pass, so the missing check is Konflate's. Obtain exact approval,
run matching [local checks](../../CONTRIBUTING.md#validate-locally),
including the flate render and the image diff Konflate would have made,
record commands/results and reason, then observe CI and Flux at the merged
revision. Include workflow checks for workflow/Renovate changes. A low-risk
docs-only direct-main change is a separate exceptional approval, with
formatting and a recorded reason; changed operational instructions still
need verification.
