#!/usr/bin/env bash
# Chart verification coverage (docs/policy/decisions.md#chart-trust, #1967, #2145). Offline: git and yq only.
#
# A chart source is a HelmRelease's inline OCIRepository chart template
# (spec.chart). Every source needs a verify block or a valid exclusion reason
# on the template, a unique (name, URL) pair, and a single-document
# helmrelease.yaml file. A standalone OCIRepository is rejected: nothing here
# would check it.
# Compare verify blocks by (name, URL), falling back to path: an exclusion
# annotation never authorizes removal or alteration without verify/declared.
#
# usage: chart-signing-coverage.sh BASE_REF HEAD_REF [true|false]
# The third argument is whether the PR has verify/declared. Exit 1 on policy
# violations, 2 on unreadable refs/manifests; diagnostics use workflow commands.
set -euo pipefail

BASE=${1:?base ref}; HEAD=${2:?head ref}; DECLARED=${3:-false}
ANNOTATION_REASON=home-ops/chart-verify-exclusion-reason
REASONS='unsigned keyed-unpinned verifier-gap unverifiable'
# tojson of an absent verify block, base64-encoded as the source rows carry it.
EMPTY_VERIFY="$(printf '""\n' | base64)"

# Fixtures and archived trees run outside the checkout. Keep its pinned yq.
yq="$(mise -C "$(dirname "$0")/../.." which yq)" || { echo "::error::pinned yq unavailable" >&2; exit 2; }
failed=0
err() { echo "::error file=$1::$2"; failed=1; }
die() { echo "::error::$1" >&2; exit 2; }

for ref in "$BASE" "$HEAD"; do
  git rev-parse --verify --quiet "$ref^{tree}" > /dev/null || die "ref '$ref' cannot be read"
done

# sources REF -> TSV: path, name, URL, reason, encoded verify block, document
# count, kind, control. kind is HelmRelease for a source and OCIRepository for a
# standalone one. Parse every YAML document: textual kind searches miss valid
# quoted/escaped spellings. Use "-" for absent reasons because Bash collapses
# empty tab fields. Control characters in the path, name, URL or reason are
# replaced with "?" so they cannot shift fields, and control is "true" so the
# source is rejected.
sources() {
  local ref=$1 dir path
  # A tree without kubernetes/ has no sources; git archive would refuse the pathspec.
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
# in_list VALUE LIST: exact match against one space-separated word.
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

# Whole-tree rules.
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

# Diff rules: match by identity (name and URL), then by path.
# Readers that stop early (awk's exit, grep -q) take here-strings: fed from a
# pipe, a printf still writing gets SIGPIPE and pipefail fails the run.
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
