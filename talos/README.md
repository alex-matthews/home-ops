# Talos

This directory holds the [Talos Linux](https://www.talos.dev) machine
configuration for the cluster, built in layers from YAML templates. An operator
renders a node's configuration with a task and applies it with `talosctl`;
nothing applies it automatically. [tuppr](../kubernetes/apps/tuppr-system/tuppr)
upgrades Talos and Kubernetes versions but never applies these templates.
[Node upgrades](../.agents/skills/upgrade-nodes/references/node-upgrades.md)
cover version rollouts, and [bootstrap](../bootstrap/README.md) covers a
rebuild.

## Layout

| Path                          | Purpose                                                         |
| ----------------------------- | --------------------------------------------------------------- |
| `cluster.yaml.j2`             | Documents for every node                                        |
| `controlplane.yaml.j2`        | Documents for control-plane nodes, including `machine.type`     |
| `workers.yaml.j2`             | Documents for workers; add it with the first worker             |
| `nodes/<role>/<node>.yaml.j2` | Documents for one node (its zone)                               |
| `schematic.yaml.j2`           | The shared [Image Factory](https://factory.talos.dev) schematic |
| `schematics/<node>.yaml.j2`   | A node's own schematic, where its hardware differs              |
| `mise.toml`                   | Tasks (`mise run //talos:...`)                                  |

## Rendering

`mise run //talos:render-config <node>` merges three layers:

```
talosctl machineconfig patch <(cluster.yaml.j2) \
    -p @<(controlplane.yaml.j2 | workers.yaml.j2) \
    -p @<(nodes/<role>/<node>.yaml.j2)
```

`minijinja-cli` renders each layer strictly, so an undefined value fails the
render. The cluster layer also receives the schematic ID and the node name as
`-D` defines. `talosctl` then merges each layer into those before it,
deep-merging documents of the same kind and name and appending the rest.

The task picks the role layer from the directory that holds the node's file.
Only the role layer sets `machine.type`; a node file must not, or the node
would claim one role by its path and another by its contents.

The repository holds no secrets. The bundle that `talosctl gen secrets`
writes is kept as one 1Password document, which `TALOS_SECRETS` in the
untracked `.secrets.env` identifies. The templates read it by key path, such as
`{{ certs.os.crt }}`, and a control-plane render uses every key in it. Only a
person runs `render-config`, `apply-node` or `upgrade-node`; `validate` uses a
throwaway bundle and is safe anywhere.

## Schematics

A schematic lists the system extensions and kernel arguments that the Image
Factory builds into the installer. The hidden `//talos:schematic-id` task
posts it to the factory, which returns an ID derived from its content. The
templates put that ID in the installer image, and `download-image` and
`upgrade-node` use the same one. A node whose hardware differs can have a
complete schematic of its own in `schematics/<node>.yaml.j2`. None does yet.

## Gotchas

- `machine.ca` merges as a whole: a patch that sets only `key` blanks `crt`,
  which is why `controlplane.yaml.j2` repeats the certificate beside the key.
- The bundle stores certificates and keys as base64, the v1alpha1 encoding,
  but the CA and service-account documents take PEM. The `!!binary` tag
  decodes the values as `talosctl` reads the patch.
- `apply-node --dry-run` prints its diff unredacted, keys included, and if a
  template names a key the bundle lacks, the `minijinja-cli` error prints the
  secret values around that line. Never paste either anywhere.
- Since Talos 1.15 an apply never reboots a node. A setting read only at boot,
  such as a loaded kernel module's parameters, waits for `reboot-node`, which
  drains first. Plan CRI customisation changes as drain windows.
- `machine.kubelet` stays in v1alpha1 until
  [#2057](https://github.com/alex-matthews/home-ops/issues/2057).
- A worker cannot be rendered until `workers.yaml.j2` and
  `nodes/workers/<node>.yaml.j2` exist. `workers.yaml.j2` needs
  `machine: { type: worker }` and a `KubeAPIServerCAConfig` listing the
  cluster CA certificate under `acceptedCAs`.

## Common tasks

Tasks that change a node need the administrative identities, which only a
person selects, with `MISE_ENV=admin`; the defaults are read-only (see
[access](../docs/operations/access.md)).

```sh
mise run //talos:render-config <node>             # render a node's configuration to stdout
mise run //talos:apply-node <node>                # render and apply it
mise run //talos:upgrade-node <node>              # upgrade Talos to the image the render names
mise run //talos:upgrade-k8s <version>            # upgrade Kubernetes across the cluster
mise run //talos:validate                         # validate every node offline with a throwaway bundle
mise run //talos:download-image <version> [node]  # fetch a metal ISO from the Image Factory
mise run //talos:reboot-node <node>               # cordon, drain, reboot and uncordon
mise run //talos:talosconfig [admin|reader]       # renew a client certificate
```

Apply to one node at a time, from a network that reaches the nodes: dry-run,
apply, then check etcd membership, KubePrism and whatever the change touched
before the next node.

A control-plane node's running configuration can rebuild the bundle, for
example after `talosctl rotate-ca`. The output is the whole bundle: store it
as the 1Password document and nowhere else.

```sh
talosctl -n <node> get machineconfig v1alpha1 -o jsonpath='{.spec}' |
    talosctl gen secrets --from-controlplane-config /dev/stdin -o -
```

After refactoring the templates, compare renders from before and after, then
check that `apply-node <node> --dry-run` reports "No changes." on every node.
