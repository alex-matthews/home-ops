# Talos

This directory holds the [Talos Linux](https://www.talos.dev) machine
configuration for the cluster. Patches of several YAML documents build the
configuration in layers. Nothing applies this directory automatically. Tasks
render the configuration on demand, and `talosctl` pushes it to the nodes;
[tuppr](../kubernetes/apps/tuppr-system/tuppr) only upgrades versions.

## Layout

| Path                          | Purpose                                                                   |
| ----------------------------- | ------------------------------------------------------------------------- |
| `cluster.yaml.j2`             | Documents applied to every node                                           |
| `controlplane.yaml.j2`        | Control-plane-only documents, including `machine.type`                    |
| `workers.yaml.j2`             | Worker-only documents (does not exist yet, created with the first worker) |
| `nodes/<role>/<node>.yaml.j2` | Per-node documents (zone)                                                 |
| `schematic.yaml.j2`           | Shared [Image Factory](https://factory.talos.dev) schematic               |
| `schematics/<node>.yaml.j2`   | Optional per-node schematic override                                      |
| `mise.toml`                   | Tasks (`mise run //talos:...`)                                            |

## Rendering

`mise run //talos:render-config <node>` builds the final machine
configuration in three layers:

```
talosctl machineconfig patch <(cluster.yaml.j2) \
    -p @<(controlplane.yaml.j2 | workers.yaml.j2) \
    -p @<(nodes/<role>/<node>.yaml.j2)
```

Each layer passes through `minijinja-cli` (strict Jinja templating) before
`talosctl` merges the layers. The task passes the schematic ID and the node
name as `-D` defines. `talosctl` merges each later patch into the earlier
layers with a strategic merge. It deep-merges documents that have the same
kind and name, and it appends new documents.

The directory of a node file is the single source of truth for the role of
the node. The task chooses the role patch from the `nodes/<role>/` directory
that contains the node file. The role patch sets `machine.type`, and the node
file does not. As a result, a node cannot claim one role by filename and a
different role by content.

This repository holds no secrets. A 1Password document in a vault the
cluster's Connect token cannot read holds the secrets bundle that
`talosctl gen secrets` writes; `TALOS_SECRETS` in the untracked `.secrets.env`
holds its item ID. The templates read its values by key path, for example
`{{ certs.os.crt }}`. Only a human renders or applies: the output holds every
key in the bundle.

## Schematics

The schematic defines the Image Factory build: the system extensions and the
kernel arguments. The hidden `//talos:schematic-id` task sends the schematic
to the factory with a POST request. The factory returns an ID that it derives
from the content. The templates put this ID in the installer image of the
`UnattendedInstallConfig` document. The `download-image` and `upgrade-node`
tasks use the same ID. If `schematics/<node>.yaml.j2` exists, the task uses it
for that node; an override is a complete file, not a list of differences. No
overrides exist today.

## Gotchas

- `machine.ca` merges as one unit of certificate and key. A patch that
  supplies only `key` blanks `crt`, so `controlplane.yaml.j2` repeats the
  `crt` reference next to the key.
- The bundle holds certificates and keys as base64 (the v1alpha1 format), but
  the CA and service account documents take PEM. The YAML `!!binary` tag
  decodes the base64 when `talosctl` parses the patch.
- If a template names a bundle key that does not exist, the `minijinja-cli`
  error prints the secret values near that line.
- `.machine.kubelet` stays in v1alpha1. A `KubeletConfig` document replaces
  the whole block and has no `extraMounts`, and OpenEBS needs the
  `/var/openebs/local` bind mount until the Servers rebuild (#2057).
- `apply-config --dry-run` prints an unredacted diff: when a key changes or
  moves, the key is in it. Never paste it anywhere.
- An apply never reboots a node. A changed kernel module takes effect only
  after one: use `reboot-node`, which drains first. Plan CRI customisation
  changes as drain windows.
- The render of a worker fails until `workers.yaml.j2` and `nodes/workers/`
  exist. `workers.yaml.j2` needs `machine: { type: worker }` and a
  `KubeAPIServerCAConfig` that lists the cluster CA certificate under
  `acceptedCAs`.

## Common tasks

```sh
mise run //talos:render-config <node>   # render a node's full machine config to stdout
mise run //talos:apply-node <node>      # render and apply (talosctl apply-config)
mise run //talos:upgrade-node <node>    # upgrade Talos using the node's schematic image
mise run //talos:upgrade-k8s <version>  # upgrade Kubernetes across the cluster
mise run //talos:validate               # validate every node's config with a generated secrets bundle
mise run //talos:download-image <version> # fetch a metal ISO from the Image Factory
mise run //talos:reboot-node <node>     # cordon, drain and reboot
mise run //talos:talosconfig [reader]   # renew the admin or read-only client certificate
```

Apply one node at a time from a network that reaches the nodes: dry-run,
apply, then check etcd membership, KubePrism and the changed resources before
the next node. [Node upgrades](../.agents/skills/upgrade-nodes/references/node-upgrades.md)
cover version rollouts; [bootstrap](../bootstrap/README.md) covers a rebuild.

A control plane node that still runs the old configuration can rebuild the
bundle, for example after `talosctl rotate-ca`:

```sh
talosctl -n <node> get machineconfig v1alpha1 -o jsonpath='{.spec}' |
    talosctl gen secrets --from-controlplane-config /dev/stdin -o -
```

After a refactor of these templates, diff the rendered output before and
after. Then make sure that `apply-node <node> --dry-run` reports "No changes."
on every node.
