# Talos

This directory holds the [Talos Linux](https://www.talos.dev) machine
configuration for the cluster, written as YAML templates that merge in layers.
Nothing applies it automatically: a person runs a task to render one node's
configuration, and `talosctl` applies it to that node.

## Layout

| Path                          | Purpose                                                         |
| ----------------------------- | --------------------------------------------------------------- |
| `cluster.yaml.j2`             | Documents for every node                                        |
| `controlplane.yaml.j2`        | Documents for control-plane nodes, including `machine.type`     |
| `workers.yaml.j2`             | Documents for workers; not written yet                          |
| `nodes/<role>/<node>.yaml.j2` | Documents for one node; today, only its zone label              |
| `schematic.yaml.j2`           | The shared [Image Factory](https://factory.talos.dev) schematic |
| `schematics/<node>.yaml.j2`   | One node's own schematic; none exists yet                       |
| `mise.toml`                   | Tasks (`mise run //talos:...`)                                  |

## Rendering

`mise run //talos:render-config <node>` builds a node's configuration from
three layers: cluster, role and node.

```
talosctl machineconfig patch <(cluster.yaml.j2) \
    -p @<(controlplane.yaml.j2 | workers.yaml.j2) \
    -p @<(nodes/<role>/<node>.yaml.j2)
```

`minijinja-cli` renders each layer in strict mode, so an undefined value fails
the render. The task passes the schematic ID and the node name as `-D`
defines, to the cluster layer only. `talosctl` then merges each layer into the
ones before it: it deep-merges documents of the same kind and name, and
appends new documents.

The node file's directory sets the role. The task uses the worker layer if
`nodes/workers/<node>.yaml.j2` exists, and the control-plane layer otherwise.
Set `machine.type` only in the role layer: the node layer merges last, so a
node file that set it would override the role, and nothing checks for that.

The templates hold no secrets. The bundle that `talosctl gen secrets` writes
is one 1Password document, and the hidden `secrets` task fetches it by the
item ID that the untracked `.secrets.env` sets in `TALOS_SECRETS`. The cluster
and role layers read the bundle by key path, for example `{{ certs.os.crt }}`;
a node file receives no values at all.

A control-plane render contains the cluster's root keys and tokens. So only a
person runs `render-config`, `apply-node` (even with `--dry-run`) or
`upgrade-node`, each of which renders. Anyone, agents and CI included, can run
`validate`: it renders every node with a throwaway bundle generated in memory,
and it contacts no node and no factory.

## Schematics

A schematic lists the system extensions and kernel arguments that the Image
Factory builds into the installer. The hidden `schematic-id` task posts the
schematic to the factory, which returns an ID derived from the content. The
templates put that ID in the installer image of the `UnattendedInstallConfig`
document, and `download-image` and `upgrade-node` use the same ID.

Every node uses the shared `schematic.yaml.j2` unless
`schematics/<node>.yaml.j2` exists. That file replaces the shared schematic
whole, so write a complete schematic in it, not a list of differences.

Applying a configuration never reinstalls a node: Talos uses the install
configuration only at an install or an upgrade. A changed schematic therefore
reaches a node at its next upgrade, by tuppr or by `upgrade-node`.

## Gotchas

- `machine.ca` merges as one unit of certificate and key, so a layer that
  sets only `key` blanks `crt`. That is why `controlplane.yaml.j2` repeats
  `crt` beside `key`.
- The bundle stores certificates and keys as base64, the `v1alpha1` encoding,
  but the CA and service-account documents take PEM. The YAML `!!binary` tag
  decodes the values when `talosctl` reads the layer.
- The `apply-node --dry-run` diff is unredacted, keys included. Never paste
  it.
- A `minijinja-cli` error prints the values near the failing line, so
  `render-config` hides the error when the bundle is involved. `validate`
  shows it with a throwaway bundle; if `validate` passes, the real bundle
  lacks a key.
- Applying a configuration to a running node never reboots it: Talos 1.15
  removed `--mode=reboot`. A setting that Talos reads only at boot, such as a
  kernel module's parameters, takes effect at the next reboot, so follow the
  apply with `reboot-node`.
- Adding, changing or removing a CRI customisation restarts containerd. Drain
  the node before you apply one.
- No worker can be rendered until `workers.yaml.j2` and
  `nodes/workers/<node>.yaml.j2` exist. `workers.yaml.j2` needs
  `machine: { type: worker }` and a `KubeAPIServerCAConfig` that lists the
  cluster CA certificate under `acceptedCAs`.

## Common tasks

The default identities are read-only. A task that changes a node needs the
administrative ones, which only a person selects, with `MISE_ENV=admin`; see
[access](../docs/operations/access.md).

```sh
mise run //talos:render-config <node>             # print a node's configuration
mise run //talos:apply-node <node>                # render it and apply it
mise run //talos:upgrade-node <node>              # upgrade Talos to the installer image the render names
mise run //talos:upgrade-k8s <version>            # upgrade Kubernetes on the whole cluster
mise run //talos:validate                         # validate every node's render; needs no secrets
mise run //talos:download-image <version> [node]  # download a metal ISO from the Image Factory
mise run //talos:reboot-node <node>               # cordon, drain, reboot and uncordon a node
mise run //talos:shutdown-node <node>             # shut a node down
mise run //talos:talosconfig [admin|reader]       # renew a Talos client certificate
```

[tuppr](../kubernetes/apps/tuppr-system/tuppr) makes the routine Talos and
Kubernetes version upgrades, which
[node upgrades](../.agents/skills/upgrade-nodes/references/node-upgrades.md)
describes. `upgrade-node` and `upgrade-k8s` are for an upgrade that a person
makes by hand.

`reset-node` and `reset-cluster` wipe nodes.
[Bootstrap](../bootstrap/README.md) covers them, and a full rebuild.

Apply a change to one node at a time. Run `apply-node <node> --dry-run`, then
apply, then check etcd membership, KubePrism and whatever the change touched
before you start the next node.

After refactoring the templates, show that the renders did not change. Compare
checksums of each render from before and after, without saving the renders.
Then check that `apply-node <node> --dry-run` reports "No changes." on every
node.

A person can rebuild the bundle from a control-plane node's running
configuration, for example after `talosctl rotate-ca`; reading it needs the
administrative identities. Hold the bundle in memory and save it only once it
has every key the templates read, so that a failed or partial read cannot
replace the stored document:

```bash
required='[.cluster.id, .cluster.secret, .secrets.bootstraptoken,
    .secrets.secretboxencryptionsecret, .trustdinfo.token, .certs.os.crt,
    .certs.os.key, .certs.etcd.crt, .certs.etcd.key, .certs.k8s.crt,
    .certs.k8s.key, .certs.k8saggregator.crt, .certs.k8saggregator.key,
    .certs.k8sserviceaccount.key] | all'
bundle="$(talosctl -n <node> get machineconfig v1alpha1 -o jsonpath='{.spec}' |
    talosctl gen secrets --from-controlplane-config /dev/stdin -o -)" &&
    yq -e "$required" >/dev/null <<<"$bundle" &&
    op document edit "$TALOS_SECRETS" - --file-name secrets.yaml <<<"$bundle"
unset bundle required
```
