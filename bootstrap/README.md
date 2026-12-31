# Bootstrap and Full Rebuild

Verified 2026-10-05 against the repository at `main`; the sequence was not
run.

Use this sequence for a cold start or full rebuild. [Restore-data](../.agents/skills/restore-data/SKILL.md)
links the detailed restore procedures; the [maintenance skill](../.agents/skills/maintenance-window/SKILL.md)
owns durable holds and destructive execution. Read both before planning the
window. Bootstrap renders secrets and writes credential files, so a human
runs those tasks. Read-only inspection remains available to agents.

## Preflight

Any failed prerequisite stops the window:

1. Choose the Git revision, reviewing open PRs that might affect recovery.
   Record nodes, PVCs, addresses, source-verification state and workload/data
   baselines against which recovery will be judged.
2. Confirm the [external dependencies](../ARCHITECTURE.md#layers-and-owners)
   are available, especially the gateway and NAS/Garage. Stop if the gateway
   is degraded or degrades during the window. Arrange administrative access,
   human-supplied bootstrap/decryption inputs, password-manager access and
   console/physical access to every node. Include [workbench login recovery](../docs/operations/workbench.md#login).
3. At GO time, every protected app needs a successful, non-zero snapshot
   younger than 24 hours in **both** repositories. Any missing result stops
   teardown; earlier evidence is not the current gate.
4. PostgreSQL needs a completed base backup younger than 24 hours and a
   reported recovery window. Durably stop every consumer, confirm no client
   connections, switch the final WAL segment and confirm that exact segment
   archived. Freshly exclude surviving old archivers before any successor
   writes to the same archive. [PostgreSQL](../.agents/skills/restore-data/references/postgresql.md)
   defines the recovery and migration checks.
5. Drain every node and confirm no RBD mounts with fresh, successful reads
   on each. `reset-cluster` repeats that read and resets nothing unless every
   node answers and has no RBD mount; `reset-node` has no such guard.

These gates protect planned teardown. After failure, preserve the baseline
and inspect surviving volumes, snapshots, PostgreSQL timelines and archivers.
Unavailable state cannot prove fresh destructive preconditions: stop, and
obtain a new approved recovery plan before further resets.

## Execution

Approve the exact reset and disk selection before acting, planning for complete
Ceph data loss. The [reset tasks](../talos/mise.toml) select STATE/EPHEMERAL
labels unless given `--force`; that alone does not establish which physical
disks are erased. Confirm maintenance mode on every node before bootstrap:

```bash
talosctl -n <node> -e <node> version --insecure
```

A human runs `MISE_ENV=admin mise run //bootstrap:cluster` from the main
checkout, since the default read-only identities cannot bootstrap. It follows
[mise.toml](mise.toml):

1. Render/apply node configuration; the recognised certificate-required
   response skips an already-configured node.
2. Bootstrap etcd and obtain a direct-node kubeconfig (`--direct`). The etcd
   loop retries on every failure, so stop and diagnose unexpected output.
3. Apply base resources, [human-resolved bootstrap inputs](kustomize/personal)
   and [CRDs](helmfile/crds.yaml), then install the [core charts](helmfile/apps.yaml),
   outside Flux's [signature verification](../docs/policy/decisions.md#chart-trust).
   Before Flux, `owners` gives it Helm's fields. A failure leaves some changed:
   fix it and rerun. If `flux-instance` fails, inspect it and don't rerun.
4. Write the final kubeconfig. Cilium networking is applied before Flux. Keep
   [direct access](../docs/recovery/break-glass.md) until the hostname check
   `kubectl --kubeconfig ./kubeconfig get --raw=/readyz` returns `ok`.

Flux then reconciles Kubernetes declarations; machine and external state keep
their own owners. Verify machine changes through [affected-resource readback](../talos/README.md),
not a generic sysctl check. Inspect conditions/events and missing dependencies
or storage before proposing a retry. Failed Kustomization applies and
[Helm installs and upgrades](../kubernetes/apps/flux-system/flux-operator/instance/helmrelease.yaml)
retry without limit. Correct the prerequisite first; resets require exact
approval. Failed population follows [claim-specific diagnosis](../.agents/skills/restore-data/references/app-volumes.md#pvc-lifecycle),
never a blanket deletion or hand-population remedy. Stop on failed signature
verification or other unexpected behaviour; do not bypass checks.

## Acceptance

Confirm the intended revision, Ready Kustomizations/HelmReleases, verification
success on configured sources, and restored baseline addresses/resources.
In `kubectl get --show-managed-fields -o json`, every core chart object has a
`helm-controller` Apply entry; only the FluxInstance and a 1Password CRD also
have a `helm` one. Claims must complete population and their Restore state must
agree with [content evidence](../.agents/skills/restore-data/references/app-volumes.md#verifying-restored-content).
Also require an available replica of each protected app: its first install is
Ready without a pod, and Zeroscaler holds NFS apps at zero while NFS is down.
Check PostgreSQL's recovered data, roles/extensions, replication, resumed
archiving and actual consumer recovery; earlier drills held consumers stopped,
so they do not prove unattended recovery. Collect recovery logs promptly while
the observation stack itself rebuilds. For Kubernetes read-only access, a human
deletes any pre-rebuild `kubeconfig-readonly` in the main checkout, because the
task would trust its expiry, then runs `mise run //kubernetes:readonly-token`
there with the new administrative kubeconfig ([access](../docs/operations/access.md)).
