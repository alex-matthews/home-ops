#!/usr/bin/env bash
# usage: chart-signing-inventory.sh [--tsv]
# "Verified" reports the configured check. No signatures are fetched.
set -euo pipefail

ANNOTATION_REASON=home-ops/chart-verify-exclusion-reason
# Both mirror and promoter signatures indicate mirror custody.
export MIRROR_ISSUER='^https://token\.actions\.githubusercontent\.com$'
export MIRROR_SUBJECT='^https://github\.com/home-operations/charts-mirror/\.github/workflows/app-builder\.yaml@refs/heads/main$'
export PROMOTER_ISSUER='^https://accounts\.google\.com$'
export PROMOTER_SUBJECT='^krel-trust@k8s-releng-prod\.iam\.gserviceaccount\.com$'
yq="$(mise -C "$(dirname "$0")/../.." which yq)"

rows="$(find kubernetes -name helmrelease.yaml -print0 | sort -z |
  while IFS= read -r -d '' path; do
    if [[ "$path" == *[[:cntrl:]]* ]]; then
      printf 'Control character in chart path %q\n' "$path" >&2
      exit 1
    fi
    printf '%s\0' "$path"
  done |
  xargs -0 -r "$yq" -Nr "select(.spec.chart.kind == \"OCIRepository\") | .spec.chart | [filename, .spec.url, (.spec.ref.tag // .spec.ref.digest // \"\"), (.spec.verify != null), (.metadata.annotations[\"$ANNOTATION_REASON\"] // \"undeclared\"), ([.spec.verify.matchOIDCIdentity[]?.subject] | join(\" \")), (.spec.verify.provider == \"cosign\" and ([.spec.verify.matchOIDCIdentity[]? | select((.issuer == strenv(MIRROR_ISSUER) and .subject == strenv(MIRROR_SUBJECT)) or (.issuer == strenv(PROMOTER_ISSUER) and .subject == strenv(PROMOTER_SUBJECT)))] | length > 0))] | @tsv" |
  awk -F'\t' 'BEGIN { OFS = "\t" } $1 == "" { next } { if ($4 == "true") print $1, $2, $3, "verified", $6, ($7 == "true" ? "mirror custody" : ""); else print $1, $2, $3, $5, "", "" }')"

if [ "${1:-}" = "--tsv" ]; then printf '%s\n' "$rows"; exit 0; fi

verified="$(printf '%s\n' "$rows" | awk -F'\t' '$4 == "verified"' | wc -l | tr -d ' ')"
excluded="$(printf '%s\n' "$rows" | awk -F'\t' '$4 != "verified"' | wc -l | tr -d ' ')"
echo "## Chart sources: $verified verified, $excluded excluded"
echo
echo "### Excluded, by declared reason"
echo
echo "| Manifest | Source | Pin | Reason |"
echo "| --- | --- | --- | --- |"
printf '%s\n' "$rows" | awk -F'\t' '$4 != "verified" { printf "| `%s` | `%s` | `%s` | %s |\n", $1, $2, $3, $4 }'
echo
echo "### Verified, by pinned identity"
echo
echo "| Manifest | Source | Pin | Verification | Identity |"
echo "| --- | --- | --- | --- | --- |"
printf '%s\n' "$rows" | awk -F'\t' '$4 == "verified" { printf "| `%s` | `%s` | `%s` | verified%s | `%s` |\n", $1, $2, $3, ($6 == "" ? "" : " — " $6), $5 }'
