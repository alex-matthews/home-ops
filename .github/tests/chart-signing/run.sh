#!/usr/bin/env bash
# usage: run.sh [CASE...]
# In cases/*.txt, "=== NAME" starts a case and "--- SECTION" a section.
# The sections are base PATH, head PATH, expected, exit, declared (default
# false) and head-ref, which overrides the head SHA passed to Coverage.
# Paths are relative to each tree. Bodies are literal, including blank lines.
# An empty body makes an empty file. A lone @fixtures/NAME.yaml copies the
# named fixture. The runner sorts actual and expected output, keeps duplicates
# and never rewrites expectations.
set -euo pipefail
root="$(cd "$(dirname "$0")/../../.." && pwd)"
here="$root/.github/tests/chart-signing"
coverage="$root/.github/scripts/chart-signing-coverage.sh"
failed=0; passed=0
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT

materialise() { # case-file name destination
  local source=$1 wanted=$2 dest=$3 number section path body reference
  mkdir -p "$dest" "$work/sections"
  awk -v wanted="$wanted" -v out="$work/sections" '
    /^=== / { active = (substr($0, 5) == wanted); next }
    !active { next }
    /^--- / {
      if (file != "") close(file)
      section = substr($0, 5)
      file = out "/" ++n
      printf "" > file
      print n "\t" section > (out "/index")
      next
    }
    { if (file == "") exit 1; print > file }
    END { if (n == 0) exit 1 }
  ' "$source"
  while IFS=$'\t' read -r number section; do
    case "$section" in
      expected) path=expected.txt ;;
      exit) path=expected.exit ;;
      declared|head-ref) path="$section" ;;
      'base '*|'head '*) path="${section%% *}/${section#* }" ;;
      *) echo "unknown section: $section" >&2; return 1 ;;
    esac
    # Keep malformed fixture paths inside the temporary case directory.
    if [[ ! "$path" =~ ^[a-zA-Z0-9_./-]+$ || "$path" = /* || "/$path/" = */../* || "/$path/" = */./* ]]; then
      echo "invalid section path: $path" >&2; return 1
    fi
    [ ! -e "$dest/$path" ] || { echo "duplicate section path: $path" >&2; return 1; }
    mkdir -p "$(dirname "$dest/$path")"
    body="$work/sections/$number"
    reference="$(cat "$body")"
    if [[ "$reference" =~ ^@fixtures/[a-zA-Z0-9_-]+\.yaml$ ]] && [ "$(wc -l < "$body")" -eq 1 ]; then
      cp "$here/${reference#@}" "$dest/$path"
    else
      cp "$body" "$dest/$path"
    fi
  done < "$work/sections/index"
}

diff_or_fail() { # expected actual label
  if diff -u "$1" "$2" > "$work/diff"; then return 0; fi
  echo "  $3 differs:"; sed 's/^/    /' "$work/diff"; return 1
}

awk '/^=== / { print substr($0, 5) "\t" FILENAME }' "$here"/cases/*.txt | sort > "$scratch/catalog"
awk -F'\t' 'seen[$1]++ { print "duplicate case: " $1; bad=1 } END { exit bad }' "$scratch/catalog"
[ -s "$scratch/catalog" ] || { echo "no cases found" >&2; exit 1; }
cases=("$@")
if [ "${#cases[@]}" -eq 0 ]; then
  while IFS=$'\t' read -r name _; do cases+=("$name"); done < "$scratch/catalog"
fi
for name in "${cases[@]}"; do
  name="$(basename "${name%/}")"
  source="$(awk -F'\t' -v name="$name" '$1 == name { print $2 }' "$scratch/catalog")"
  [ -n "$source" ] || { echo "unknown case: $name" >&2; exit 1; }
  work="$(mktemp -d "$scratch/case.XXXXXX")"
  case="$work/input"
  materialise "$source" "$name" "$case"
  ok=1
  [ -d "$case/head" ] || { echo "missing head PATH: $name" >&2; exit 1; }
  repo="$work/repo"; mkdir -p "$repo"
  git -C "$repo" init -q -b main
  git -C "$repo" config user.email fixture@example.invalid; git -C "$repo" config user.name fixture
  cp -R "$case/base/." "$repo/"; git -C "$repo" add -A; git -C "$repo" commit -q -m base --allow-empty
  base="$(git -C "$repo" rev-parse HEAD)"
  find "$repo" -mindepth 1 -maxdepth 1 -not -name .git -exec rm -rf {} +
  cp -R "$case/head/." "$repo/"; git -C "$repo" add -A; git -C "$repo" commit -q -m head --allow-empty
  head="$(git -C "$repo" rev-parse HEAD)"
  declared="$(cat "$case/declared" 2> /dev/null || echo false)"
  [ -f "$case/head-ref" ] && head="$(cat "$case/head-ref")"
  set +e
  (cd "$repo" && "$coverage" "$base" "$head" "$declared" > "$work/out" 2>&1); code=$?
  set -e
  sort "$work/out" > "$work/out.sorted"; sort "$case/expected.txt" > "$work/exp.sorted"
  diff_or_fail "$work/exp.sorted" "$work/out.sorted" output || ok=0
  [ "$code" = "$(cat "$case/expected.exit")" ] || { echo "  exit $code, expected $(cat "$case/expected.exit")"; ok=0; }
  if [ "$ok" = 1 ]; then echo "ok   $name"; passed=$((passed + 1)); else echo "FAIL $name"; failed=$((failed + 1)); fi
  rm -rf "$work"
done
echo "$passed passed, $failed failed"
[ "$failed" = 0 ]
