#!/usr/bin/env bash
# usage: chart-signing-coverage.sh BASE_REF HEAD_REF [true|false]
# The third argument is true if the PR has the verify/declared label.
# Exit 1 means a policy violation and 2 an unreadable ref or manifest.
# See docs/policy/decisions.md#chart-exclusions-and-coverage.
set -euo pipefail

BASE=${1:?base ref}; HEAD=${2:?head ref}; DECLARED=${3:-false}
ANNOTATION_REASON=home-ops/chart-verify-exclusion-reason
REASONS='unsigned keyed-unpinned verifier-gap unverifiable'
# Match yq's encoded empty string for a missing verify block.
EMPTY_VERIFY="$(printf '""\n' | base64)"

yq="$(mise -C "$(dirname "$0")/../.." which yq)" || { echo "::error::pinned yq unavailable" >&2; exit 2; }
failed=0
err() { echo "::error file=$1::$2"; failed=1; }
die() { echo "::error::$1" >&2; exit 2; }

for ref in "$BASE" "$HEAD"; do
  git rev-parse --verify --quiet "$ref^{tree}" > /dev/null || die "ref '$ref' cannot be read"
done

# TSV fields are path, name, URL, reason, encoded verify block, document
# count, kind and control flag. A missing reason is "-" because `read`
# collapses empty tab-separated fields. Parse each document since a text
# search misses quoted or escaped kinds. Control characters become "?" to
# preserve the columns, and the flag tells the caller to reject the source.
sources() {
  local ref=$1 dir path
  # git archive rejects a missing path.
  [ -n "$(git ls-tree "$ref" -- kubernetes)" ] || return 0
  dir="$(mktemp -d)"
  git archive "$ref" -- kubernetes | tar -x -C "$dir" || { rm -rf "$dir"; die "git archive failed for '$ref'"; }
  local -a files=()
  while IFS= read -r path; do files+=("$path"); done < <(cd "$dir" && find kubernetes \( -name '*.yaml' -o -name '*.yml' \) -type f | sort)
  if [ "${#files[@]}" -gt 0 ]; then
    (cd "$dir" && "$yq" ea -r "[. | {\"path\": filename, \"doc\": .}] | group_by(.path) | .[] as \$docs | \$docs[] | .path as \$path | .doc | select(.kind == \"OCIRepository\" or (.kind == \"HelmRelease\" and .spec.chart.kind == \"OCIRepository\")) | [(\$path | sub(\"[[:cntrl:]]\"; \"?\")), ((.metadata.name // \"\") | sub(\"[[:cntrl:]]\"; \"?\")), ((.spec.chart.spec.url // \"\") | sub(\"[[:cntrl:]]\"; \"?\")), ((.spec.chart.metadata.annotations[\"$ANNOTATION_REASON\"] // \"-\") | sub(\"[[:cntrl:]]\"; \"?\")), ((.spec.chart.spec.verify // \"\") | tojson | @base64), (\$docs | length), .kind, ([\$path, (.metadata.name // \"\"), (.spec.chart.spec.url // \"\"), (.spec.chart.metadata.annotations[\"$ANNOTATION_REASON\"] // \"-\")] | join(\"\") | test(\"[[:cntrl:]]\") | tostring)] | join(\"\t\")" "${files[@]}") || { rm -rf "$dir"; die "could not parse the manifests at '$ref'"; }
  fi
  rm -rf "$dir"
}
blank() { [ "$1" = - ] && printf '' || printf '%s' "$1"; }
in_list() {
  local item
  for item in $2; do [ "$1" = "$item" ] && return 0; done
  return 1
}

head_sources="$(sources "$HEAD")" || exit 2
base_sources="$(sources "$BASE")" || exit 2
standalone="$(awk -F'\t' '$7 == "OCIRepository"' <<< "$head_sources")"
head_sources="$(awk -F'\t' '$7 == "HelmRelease"' <<< "$head_sources")"
base_sources="$(awk -F'\t' '$7 == "HelmRelease"' <<< "$base_sources")"
while IFS=$'\t' read -r path name _; do
  [ -n "$path" ] || continue
  err "$path" "OCIRepository $name is a standalone chart source; declare the chart in its HelmRelease's inline template (spec.chart) so the chart checks see it"
done <<< "$standalone"

while IFS=$'\t' read -r path name url reason verify documents _ control; do
  [ -n "$path" ] || continue
  if [ "$control" = true ]; then
    err "$path" "HelmRelease $name has a control character (shown as ?) in its path, name, chart URL or $ANNOTATION_REASON; remove it"
    continue
  fi
  reason="$(blank "$reason")"
  [ "$(basename "$path")" = helmrelease.yaml ] || err "$path" "HelmRelease $name must live in a file named helmrelease.yaml so the chart checks see it"
  [ "$documents" = 1 ] || err "$path" "HelmRelease $name must be the only YAML document in its file"
  [ -n "$name" ] && [ -n "$url" ] || err "$path" "HelmRelease has no name or no chart URL"
  if [ "$(printf '%s\n' "$head_sources" | awk -F'\t' -v n="$name" -v u="$url" '$2 == n && $3 == u' | wc -l)" -gt 1 ]; then
    err "$path" "$name at $url is declared more than once; every source needs its own name and URL"
  fi
  if [ "$verify" != "$EMPTY_VERIFY" ] && [ -n "$reason" ]; then
    err "$path" "$name has both a verify block and $ANNOTATION_REASON; a verified source carries no exclusion reason"
  elif [ "$verify" = "$EMPTY_VERIFY" ] && [ -z "$reason" ]; then
    err "$path" "$name has no verify block and no $ANNOTATION_REASON; add a verify block after re-validating the identity (docs/policy/decisions.md#chart-trust), or declare one of: ${REASONS// /, }"
  fi
  if [ -n "$reason" ] && ! in_list "$reason" "$REASONS"; then
    err "$path" "$name declares the unknown exclusion reason '$reason'; valid values: ${REASONS// /, }"
  fi
done <<< "$head_sources"

# Match name and URL first, then path. Here-strings avoid SIGPIPE under
# pipefail when awk or grep exits early.
find_base() { # name url path -> base path and verify field, or ABSENT
  awk -F'\t' -v n="$1" -v u="$2" -v p="$3" '
    $2 == n && $3 == u { print $1 "\t" $5; found = 1; exit }
    $1 == p { bypath = $1 "\t" $5 }
    END { if (!found) print (bypath == "" ? "ABSENT" : bypath) }' <<< "$base_sources"
}
guard() {
  local path=$1 msg=$2
  if [ "$DECLARED" = true ]; then
    echo "::warning file=$path::$msg (declared with the verify/declared label)"
  else
    err "$path" "$msg without the verify/declared label; docs/policy/decisions.md#chart-trust requires the re-observed identity and the reason in the pull request"
  fi
}
matched_base=""
while IFS=$'\t' read -r path name url reason after _; do
  [ -n "$path" ] || continue
  reason="$(blank "$reason")"
  before="$(find_base "$name" "$url" "$path")"
  if [ "$before" = ABSENT ]; then
    if [ "$after" = "$EMPTY_VERIFY" ]; then echo "new source without a verify block, declared ${reason:-none}: $path"; else echo "new source with a verify block: $path"; fi
    continue
  fi
  matched_base+="${before%%$'\t'*}"$'\n'
  before="${before#*$'\t'}"
  [ "$before" = "$after" ] && continue
  if [ "$after" = "$EMPTY_VERIFY" ]; then
    msg="verify block removed"
  elif [ "$before" = "$EMPTY_VERIFY" ]; then
    echo "verify block added: $path"; continue
  else
    msg="verify identity changed"
  fi
  guard "$path" "$msg"
done <<< "$head_sources"
while IFS=$'\t' read -r path name url _ before _; do
  [ -n "$path" ] || continue
  if ! grep -Fxq -- "$path" <<< "$matched_base"; then
    if [ "$before" != "$EMPTY_VERIFY" ]; then
      guard "$path" "verified source removed"
    else
      echo "source removed: $path ($name)"
    fi
  fi
done <<< "$base_sources"
exit "$failed"
