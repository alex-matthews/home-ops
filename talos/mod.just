set default-list
set default-script
set quiet
set script-interpreter := ['bash', '-euo', 'pipefail']
set shell := ['bash', '-euo', 'pipefail', '-c']

[confirm('Apply Talos config to ' + node + ' [y|N] ?')]
[doc('Apply Talos config to a node')]
apply-node node *args:
    config="$(just talos render-config "{{ node }}")"
    printf '%s\n' "$config" |
        talosctl -n "{{ node }}" apply-config -f /dev/stdin {{ args }}

[doc('Show the administrative Talos client certificate expiry')]
cert-check:
    admin="{{ justfile_dir() }}/talosconfig"
    [[ -f "$admin" ]] || just log fatal "The administrative talosconfig was not found" path "$admin"
    days_left="$(just talos cert-days-left "$admin")"
    not_after="$(talosctl --talosconfig "$admin" config info -o yaml | yq -r '.certNotAfter')"
    echo "certNotAfter=$not_after daysLeft=$days_left"
    (( days_left >= 0 )) || { echo "Talos client certificate has expired" >&2; exit 2; }

[arg('role', pattern='admin|reader')]
[confirm('Renew Talos client certificate [y|N] ?')]
[doc('Renew a Talos client certificate from the administrative talosconfig: admin (talosconfig) or reader (talosconfig-readonly)')]
cert-renew role="admin":
    admin="{{ justfile_dir() }}/talosconfig"
    out="$admin"
    [[ "{{ role }}" == "reader" ]] && out="{{ justfile_dir() }}/talosconfig-readonly"
    [[ -f "$admin" ]] || just log fatal "The administrative talosconfig mints both roles; not found" path "$admin"
    info="$(talosctl --talosconfig "$admin" config info -o yaml)"
    nodes=()
    while IFS= read -r node; do nodes+=("$node"); done < <(yq -r '.nodes[]' <<<"$info")
    endpoints=()
    while IFS= read -r endpoint; do endpoints+=("$endpoint"); done < <(yq -r '.endpoints[]' <<<"$info")
    endpoint="${endpoints[0]}"
    tmpd="$(mktemp -d)"
    trap 'rm -rf "$tmpd"' EXIT
    new="$tmpd/talosconfig.new"
    # `config new` targets exactly one node and copies only the endpoints, so
    # the new file gets every node and endpoint from the administrative one.
    talosctl --talosconfig "$admin" -n "$endpoint" config new "$new" \
        --roles "os:{{ role }}" --crt-ttl "8760h"
    talosctl --talosconfig "$new" config node "${nodes[@]}"
    talosctl --talosconfig "$new" config endpoint "${endpoints[@]}"
    talosctl --talosconfig "$new" -n "$endpoint" version >/dev/null
    if [[ -f "$out" ]]; then
        cp "$out" "$out.bak.$(date +%Y%m%d%H%M%S)"
    fi
    mv "$new" "$out"
    talosctl --talosconfig "$out" config info -o yaml | yq -r '"certNotAfter=" + .certNotAfter'
    if [[ "{{ role }}" == "admin" ]]; then
        just log warn "Save the new talosconfig to 1Password; a new Mac restores it from there"
    fi

[doc('Download Talos machine image')]
download-image version node="":
    SCHEMATIC="$(just talos schematic-id "{{ node }}")"
    curl -fL --remove-on-error --retry 5 --retry-delay 5 --retry-all-errors --progress-bar \
        -o "{{ source_directory() }}/talos-{{ version }}-${SCHEMATIC:0:8}.iso" \
        "https://factory.talos.dev/image/${SCHEMATIC}/{{ version }}/metal-amd64.iso"
    just log info "Downloaded Talos" version "{{ version }}" schematic "${SCHEMATIC}"

[confirm('Reboot node ' + node + ' [y|N] ?')]
[doc('Reboot a node; cordons and drains first so the kubelet shutdown does not reschedule onto it')]
reboot-node node:
    kubectl cordon "{{ node }}"
    kubectl drain "{{ node }}" --ignore-daemonsets --delete-emptydir-data --timeout=10m
    talosctl -n "{{ node }}" reboot
    kubectl uncordon "{{ node }}"

[doc('Render Talos config for a node and validate it strictly for metal')]
render-config node:
    dir="{{ source_directory() }}"
    schematic="$(just talos schematic-id "{{ node }}")"
    role="controlplane"
    if [[ -f "$dir/nodes/workers/{{ node }}.yaml.j2" ]]; then
        role="workers"
    fi
    # Render each layer before patching: a failure inside <(...) goes unseen
    # and would leave talosctl patching empty input.
    cluster="$(just template "$dir/cluster.yaml.j2" -D "schematic=$schematic")"
    role_patch="$(just template "$dir/${role}.yaml.j2")"
    node_patch="$(just template "$dir/nodes/${role}/{{ node }}.yaml.j2")"
    config="$(talosctl machineconfig patch <(printf '%s\n' "$cluster") \
        -p @<(printf '%s\n' "$role_patch") \
        -p @<(printf '%s\n' "$node_patch"))"
    diag="$(printf '%s\n' "$config" |
        talosctl validate --mode metal --strict --config /dev/stdin 2>&1)" || {
        printf '%s\n' "$diag" >&2
        exit 1
    }
    printf '%s\n' "$diag" >&2
    # --strict still exits 0 for some warnings, so refuse any it prints.
    if [[ "$diag" == *"WARNING: "* ]]; then
        just log fatal "talosctl validate reported warnings" node "{{ node }}"
    fi
    printf '%s\n' "$config"

[confirm('Reset all nodes (--force for full wipe) [y|N] ?')]
[doc('Reset all nodes (--force for full wipe); refuses while any node still maps an RBD volume')]
reset-cluster *args:
    for node in $(talosctl config info -o yaml | yq -r '.nodes[]'); do
        if talosctl -n "$node" mounts 2>/dev/null | grep -q '/dev/rbd'; then
            just log fatal "Node still maps Ceph RBD volumes; drain all nodes first so no reset wipes the monitors under another node's mounts" node "$node"
        fi
    done
    mode="maintenance"; pass=()
    wipe=(--system-labels-to-wipe STATE --system-labels-to-wipe EPHEMERAL)
    for arg in {{ args }}; do
        if [[ "$arg" == "--force" ]]; then
            mode="full"; wipe=()
        else
            pass+=("$arg")
        fi
    done
    for node in $(talosctl config info -o yaml | yq -r '.nodes[]'); do
        just log info "Resetting node" node "$node" mode "$mode"
        talosctl -n "$node" reset --reboot --wait=false --graceful=false "${wipe[@]}" "${pass[@]}"
    done

[confirm('Reset node ' + node + ' (--force for full wipe) [y|N] ?')]
[doc('Reset a node (--force for full wipe)')]
reset-node node *args:
    mode="maintenance"; pass=()
    wipe=(--system-labels-to-wipe STATE --system-labels-to-wipe EPHEMERAL)
    for arg in {{ args }}; do
        if [[ "$arg" == "--force" ]]; then
            mode="full"; wipe=()
        else
            pass+=("$arg")
        fi
    done
    just log info "Resetting node" node "{{ node }}" mode "$mode"
    talosctl -n "{{ node }}" reset --reboot --wait=false --graceful=false "${wipe[@]}" "${pass[@]}"

[confirm('Shutdown node ' + node + ' [y|N] ?')]
[doc('Shutdown a node')]
shutdown-node node *args:
    talosctl -n "{{ node }}" shutdown --force {{ args }}

[confirm('Upgrade Kubernetes to ' + version + ' [y|N] ?')]
[doc('Upgrade Kubernetes version on the cluster')]
upgrade-k8s version:
    endpoint="$(just talos talos-endpoint)"
    talosctl -n "$endpoint" upgrade-k8s --to {{ version }}

[confirm('Upgrade node ' + node + ' [y|N] ?')]
[doc('Upgrade Talos version on a node')]
upgrade-node node *args:
    image="$(just talos machine-image "{{ node }}")"
    talosctl -n "{{ node }}" upgrade -i "$image" --timeout=10m {{ args }}

[private]
cert-days-left file:
    not_after="$(talosctl --talosconfig "{{ file }}" config info -o yaml | yq -r '.certNotAfter')"
    jq -nr --arg d "$not_after" '(($d + "T00:00:00Z" | fromdateiso8601) - now) / 86400 | floor'

# Run by the mise enter hook: a local read, silent unless the administrative
# talosconfig, which everything else is minted from, is due for renewal.
[private]
cert-reminder days="30":
    talosconfig="{{ justfile_dir() }}/talosconfig"
    if [[ -f "$talosconfig" ]] && days_left="$(just talos cert-days-left "$talosconfig" 2>/dev/null)" && (( days_left <= {{ days }} )); then
        just log warn "Talos client certificate expires soon; run: just talos cert-renew" daysLeft "$days_left"
    fi

[private]
machine-image node:
    just talos render-config "{{ node }}" |
        yq -r -e 'select(.kind == "UnattendedInstallConfig") | .installer.image'

[private]
schematic-file node="":
    file="{{ source_directory() }}/schematic.yaml.j2"
    if [[ -n "{{ node }}" ]]; then
        for f in "{{ source_directory() }}"/nodes/*/"{{ node }}".schematic.yaml.j2; do
            [[ -f "$f" ]] && file="$f"
        done
    fi
    echo "$file"

[private]
schematic-id node="":
    file="$(just talos schematic-file "{{ node }}")"
    schematic="$(just template "$file")"
    id="$(printf '%s\n' "$schematic" |
        curl -fsSX POST --data-binary @- https://factory.talos.dev/schematics |
        jq -r '.id | strings')"
    [[ "$id" =~ ^[0-9a-f]{64}$ ]] ||
        just log fatal "The Image Factory returned no valid schematic ID"
    echo "$id"

[private]
talos-endpoint:
    talosctl config info -o yaml | yq -r -e '.endpoints[0]'
