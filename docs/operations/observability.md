# Observability

Verified 2026-10-05 against the repository at `main`; not against the live
cluster.

Start with the home-ops cockpit dashboard in Grafana at
`grafana.${SECRET_DOMAIN}`, then alerts, affected workloads' logs and current
object descriptions/events.
[Architecture](../../ARCHITECTURE.md#seeing-failures) explains why observation
can fail with the cluster.

Place a failure in one of three kinds before diagnosing it:

- **A revision not applied.** If a Kustomization or HelmRelease is not Ready,
  read its conditions and events. If all are Ready on an old revision, compare
  `GitRepository/flux-system` with the Git revision in the metadata of the app's
  ExternalArtifact: if only Git has moved on, `ArtifactGenerator/apps` is stuck.
- **An unhealthy workload.** The objects applied, but pods crash, stay
  pending or fail probes. Read pod status, events and the firing alerts.
- **A running app behaving wrongly.** All is healthy; use its logs and metrics.

The cockpit queries VictoriaMetrics' firing alerts without Alertmanager
suppression. Check Alertmanager's alert status and the [declared
silences](../../kubernetes/apps/observability/silence-operator/silences) before
reporting a condition as new; a new silence is a `Silence` added there
by pull request. During a Talos upgrade, tuppr also holds a temporary silence
in Alertmanager itself; its IDs are in the TalosUpgrade's
`status.alertSilenceIDs`, and it lifts shortly after the run ends. Suppression is context with an expiry, not proof of health.
Inspect rule evaluation errors before interpreting garbled annotations. The
[failed-jobs
panel](../../kubernetes/apps/observability/grafana/dashboards/home-ops/cockpit/prometheusrule.yaml)
counts Jobs with recent failures, not failed backups; inspect the owning
Snapshot/Restore using [backups](backups.md#maintenance-and-health).

VictoriaMetrics keeps a year, downsampled after 30 days; VictoriaLogs keeps a
year or 45 GiB. Check collection and the available window before concluding an
old event is absent. VictoriaLogs can retain Job logs after their pods are
gone. Use namespace/pod/container selectors, a time range and a result limit
in [LogsQL](https://docs.victoriametrics.com/victorialogs/querying/).
[Datasource declarations](../../kubernetes/apps/observability/grafana/instance/grafanadatasource.yaml)
identify the services. For API queries through a short-lived port-forward,
select the [authorised identity](access.md), confirm the tunnel and response
succeeded, and close it afterwards. Failed access is not an empty data set.
