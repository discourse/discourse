#!/usr/bin/env bash
# Checks that analyze.sh reports external usages: modifyClass patches split across lines by
# prettier, curly invocations, and single-quoted requires, with ripgrep and the grep fallback.
#
# Usage: .skills/discourse-glimmer-conversion/scripts/test-analyze.sh
set -uo pipefail

script_dir="$(cd -P -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)" || exit $?
core_dir="$(git -C "$script_dir" rev-parse --show-toplevel)" || exit $?
target="$core_dir/frontend/discourse/app/components/d-navigation.gjs"
fixtures="$(mktemp -d)" || exit $?
trap 'rm -rf "$fixtures"' EXIT

initializers="$fixtures/all-the-plugins/official/fixture/assets/javascripts/discourse/initializers"
mkdir -p "$initializers"
cat > "$initializers/multi-line.js" <<'JS'
api.modifyClass(
  "component:d-navigation",
  (Superclass) => class extends Superclass {}
);
JS
cat > "$initializers/single-line.js" <<'JS'
api.modifyClass("component:d-navigation", { pluginId: "fixture" });
JS

cat > "$initializers/curly.hbs" <<'HBS'
{{d-navigation filterType="latest"}}
HBS
cat > "$initializers/require.js" <<'JS'
const DNavigation = require('discourse/components/d-navigation').default;
JS

# PATH with each directory holding rg swapped for a copy of its links minus rg, so the other
# tools there (python3 shims, git) stay reachable.
no_rg_path=""
while IFS= read -r d; do
  [[ -n "$d" ]] || continue
  if [[ -x "$d/rg" ]]; then
    shadow="$(mktemp -d "$fixtures/bin.XXXX")" || exit $?
    for f in "$d"/*; do [[ "${f##*/}" != rg ]] && ln -s "$f" "$shadow/"; done
    d="$shadow"
  fi
  no_rg_path="${no_rg_path:+$no_rg_path:}$d"
done < <(tr ':' '\n' <<<"$PATH")

failures=0
check() {
  local label="$1" path="$2" output f
  output="$(PATH="$path" ALL_THE_DIR="$fixtures" "$script_dir/analyze.sh" "$target" 2>&1)" || {
    echo "FAIL $label: analyze.sh exited $?"
    printf '%s\n' "$output" | tail -5
    failures=$((failures + 1))
    return
  }
  for f in multi-line.js:2: single-line.js:1: curly.hbs:1: require.js:1:; do
    if command grep -q "fixture/.*/$f" <<<"$output"; then
      echo "ok   $label: $f"
    else
      echo "FAIL $label: $f not reported"
      failures=$((failures + 1))
    fi
  done
}

command -v rg >/dev/null && check ripgrep "$PATH" || echo "skip ripgrep: not installed"
check "grep fallback" "$no_rg_path"
exit $(( failures > 0 ))
