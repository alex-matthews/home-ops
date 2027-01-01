# Workbench

Verified 2026-10-05 against the repository at `main`; not against the live
cluster.

Use the workbench for read-only, evidence-led triage.
[Workbench policy](../policy/decisions.md#workbench-and-automation) owns
adoption and promotion gates.

Start with Flux health, datasource reachability, alerts and bounded anomaly
metrics. Query logs once a signal identifies a workload. Report what changed,
what appears benign, what deserves attention and what evidence is missing.
Broad log hunting and duplicate PR review are poor starting points because
existing alerts and kritika already cover those paths.

## Checks

Before accepting a gateway, client or Hermes image change, verify:

- Test primary and auxiliary model requests. Hermes stays scaled to zero until
  it has a model provider and runs under gVisor. kritika reviews on a ChatGPT
  plan, signed in as its
  [docs](https://redirect.github.com/home-operations/kritika/blob/0.0.108/docs/src/content/docs/models.md#chatgpt-plans)
  describe, and calls OpenRouter directly for its fallback and embeddings,
  so a gateway change does not reach it.
- For a new Hermes image, check provider resolution, configuration defaults
  and migrations. Update the read-only ConfigMap deliberately in Git; startup
  cannot repair it. Keep migration checks enabled and preserve dashboard
  authentication on non-loopback binds.
- Discover the current MCP catalogue, verify effective read-only permissions
  and run bounded Flux, GitHub and Grafana queries. Confirm VictoriaLogs
  datasource discovery and a narrow log query using the available tools;
  [observability](observability.md) owns signal interpretation. Do not use
  generic Grafana API request tools for routine triage.

After a tool transport failure, allow Hermes's bounded reconnect handling,
verify the catalogue and retry one bounded call. Investigate persistent
failure before an approved reload/restart; distinguish it from a
model-provider failure. Change display settings rather than lowering
reasoning effort to hide visible reasoning.

Hermes runtime state is on a plain claim with no backup: it survives pod
replacement, not a rebuild or a lost claim.
