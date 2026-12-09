---
name: maintenance-window
description: Planning and execution workflow for live maintenance windows in this GitOps cluster — control-loop timeline, durable-hold analysis, and guarded destructive steps. Use whenever a change needs workloads stopped, PVCs deleted or recreated, the Flux root moved, or any imperative cluster state held across a merge.
---

# Maintenance Windows

Plan live maintenance around the controllers that continue reconciling
while workloads are stopped. Correct manifests alone do not preserve an
imperative hold across the next apply.

## The invariant

**An imperative hold is a lease, not a lock.**

A controller can overwrite an imperative change to a field it manages.
Identify the owning Git field, the controller and the next apply that can
clear each hold, including one triggered by your own merge. Suspending a
child does not help if its parent can reapply that suspension field.

A full teardown and rebuild is the largest window of all; its sequence,
guards, and the handover checks are in
`bootstrap/README.md`. Read it before planning one.

## Before the window: build the control-loop timeline

Required artifact. One row per step, no vague entries:

| #   | What the operator does | What Flux does at its next reconcile | What survives it |
| --- | ---------------------- | ------------------------------------ | ---------------- |

Rules for filling it in:

- Derive each answer from field ownership and the acting controllers, not
  intent. Name the next reconcile or apply that can clear each hold.
- A hold that must outlive a merge belongs **in the merge commit**, not in a
  `kubectl` call. Carry it in Git, or suspend the controller.
- Where an operator must stop, plan a durable hold on that operator as well
  as its resources. Analyse the parent Kustomization, HelmRelease and
  Deployment before choosing suspension or scale-to-zero; another controller
  can undo an unprotected hold. Each mutation needs its own approval.
- Name every controller that acts on the target objects, not just the
  workloads that mount them. Suspending an app's Kustomization does not stop
  Kopiur or any other operator from acting on live CRs.
- Mirror every stop with an explicit restart and verification step. Check
  whether Git owns the replica field; resuming a HelmRelease alone is not
  proof that a manually stopped workload will return.
- Note which guardrails are expected to trip (for example Tuppr blocking
  upgrades during a restore) so they are not misread as failures.
- Record the baseline the guards compare against: the expected restore
  points, the workloads that mount each target, and file counts and
  ownership from the latest snapshot.

## During the window: guard every destructive step

Destructive steps require **fresh, successful state reads**. Stop on a
failed or missing read; an empty result is not proof that a precondition
holds. Compare restore points and mounting workloads with this window's
recorded baseline immediately before each destructive action.

Every guard must fail closed: failed reads, missing evidence or a mismatch
with the approved baseline stop the destructive action. Include the actual
expected restore points and zero mounting workloads in the window plan; do
not copy a count from a previous window.

Also during execution:

- Capture restore points **before** the destructive step and verify them
  (count, non-zero content), rather than trusting that a backup ran.
- Check the reclaim policy before deleting a PVC. `Delete` can destroy the
  underlying volume; verify recovery before authorising that deletion.
- Stop and report rather than improvise. A failed restore, an unexpected
  controller action, or a guard trip needs a decision, not a workaround.
- Prefer one long-running watch to repeated polling, and report actual state
  rather than narrating expectations.

## After the window

- Validate against a recorded baseline: file counts and ownership compared to
  the pre-window snapshot stats, not just "the app started".
- Distinguish verified from assumed in the write-up. If a check could not be
  run, say which and why.
- Record what the control loop did that the plan did not predict. That is the
  reusable output of the window; the successful steps are not.

## Moving the Flux root

The root Kustomization, `flux-system`, prunes what its path stops building:
every child Kustomization, and each child then prunes its workloads and
claims. Its `deletionPolicy: Orphan` covers deleting the root, not moving
its path, and Helm remediation can put back an earlier flux-instance
release's path with pruning on, whatever the live root showed a moment ago.
So never change `sync.path` in the
[FluxInstance](../../../kubernetes/apps/flux-system/flux-instance/app/helmrelease.yaml),
or restore `kubernetes/flux/`, with a plain revert. Steps 1, 3 and 4 are
separate merges:

1. Keep the path and patch the root's `/spec/prune` to `false`, while Git
   holds no other root directory.
2. Wait until the flux-instance HelmRelease and the FluxInstance are Ready
   at their new generations, then confirm the live root is on the same path
   with pruning off. If that upgrade cannot settle, stop.
3. Add the other directory and select it, keeping prune false. If it brings
   its own parent, as `cluster-apps` was, drop the operation that adds the
   root's `/spec/patches`: it would replace the parent's own patches, and
   the children would lose decryption and the Helm defaults.
4. Re-enable pruning once the root's inventory holds nothing but the new
   parent and that parent owns the children at that revision.

## Anti-patterns

- Treating a `kubectl`-applied hold as durable across a merge.
- Suppressing individual CRs when the actor is a controller.
- Reviewing the diff and the sequence, but never modelling the reconciler as
  a participant in the window.
- Treating a successful render as complete evidence without checking its
  base, changed objects and missing-input warnings; follow
  `CONTRIBUTING.md#validate-locally`.
- Asserting a shape is schema-valid from field names alone without checking
  `required`; CRD admission is not exercised by a Kustomize render.
