# Documentation

Start with [ARCHITECTURE.md](../ARCHITECTURE.md), then the leaf for the task.
Agents route through the [AGENTS task
router](../AGENTS.md#find-the-document-for-the-task); this page is the index
for people browsing. Keep scratch notes and transcripts outside this tree.

## Index

- [CONTRIBUTING.md](../CONTRIBUTING.md): validate locally;
  [write for the record](../CONTRIBUTING.md#write-for-the-record).
- `policy/`: standing decisions.
    - [decisions.md](policy/decisions.md): the standing-decisions register,
      one `##` entry per decision.
    - [public-surfaces.md](policy/public-surfaces.md): what is exposed, to
      whom, behind which control.
- `operations/`: keeping a running cluster healthy.
    - [access.md](operations/access.md): identities and command selection.
    - [observability.md](operations/observability.md): metrics, logs, alerts
      and silences.
    - [backups.md](operations/backups.md): coverage, maintenance and health.
    - [workbench.md](operations/workbench.md): the AI workbench, its checks
      and its login.
- `recovery/`: getting something back that has failed.
    - [break-glass.md](recovery/break-glass.md): reaching the cluster when DNS
      or the router fails.
    - [node-boot.md](recovery/node-boot.md): a node that will not boot, and
      firmware.

Procedures live beside the skills that use them, and machine guidance beside
its source:

- Data recovery: [application
  volumes](../.agents/skills/restore-data/references/app-volumes.md) and
  [PostgreSQL](../.agents/skills/restore-data/references/postgresql.md);
  a whole cluster follows [bootstrap](../bootstrap/README.md).
- [Node upgrades](../.agents/skills/upgrade-nodes/references/node-upgrades.md),
  including failed upgrades and reboots.
- [App pattern](../.agents/skills/add-app/references/app-pattern.md) and the
  [maintenance window](../.agents/skills/maintenance-window/SKILL.md).
- [Talos machine configuration](../talos/README.md).
