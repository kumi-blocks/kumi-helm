#!/bin/bash
# Asserts that every service chart puts global.installation in the environment of its pods as KUMI_INSTALLATION (ADR 42),
# and leaves the variable out without it. Needs helm, jq and yq.
set -euo pipefail
cd "$(dirname "$0")/.."

read_installations() {
  helm template ci "charts/$1" -f "charts/$1/ci/ci-values.yaml" "${@:2}" |
    yq -o json -I 0 'select(.kind == "ConfigMap")' |
    jq -r 'select(.metadata.name | endswith("-files") | not) | .data.KUMI_INSTALLATION // ""' | sort -u
}

failed=0
check() {
  local got
  got=$(read_installations "${@:2}")
  if [ "$got" != "$1" ]; then
    printf 'FAIL %s\nwant KUMI_INSTALLATION=%s\ngot  %s\n' "${*:2}" "$1" "$got" >&2
    failed=1
  fi
}

for chart in core-kura platform-kagi platform-kanri platform-kiroku platform-mado platform-nagare; do
  check "" "$chart"
  check saas "$chart" --set global.installation=saas
done

[ "$failed" = 0 ] && echo "installation ok"
exit "$failed"
