#!/bin/bash
# Asserts that every service chart puts global.installation (ADR 42) and global.trustedProxies (ADR 01) in the environment
# of its pods, and leaves each variable out without its value. Needs helm, jq and yq.
set -euo pipefail
cd "$(dirname "$0")/.."

read_variable() {
  helm template ci "charts/$2" -f "charts/$2/ci/ci-values.yaml" "${@:3}" |
    yq -o json -I 0 'select(.kind == "ConfigMap")' |
    jq -r --arg name "$1" 'select(.metadata.name | endswith("-files") | not) | .data[$name] // ""' | sort -u
}

failed=0
check() {
  local got
  got=$(read_variable "$1" "${@:3}")
  if [ "$got" != "$2" ]; then
    printf 'FAIL %s\nwant %s=%s\ngot  %s\n' "${*:3}" "$1" "$2" "$got" >&2
    failed=1
  fi
}

for chart in core-kura core-mamori platform-kagi platform-kanri platform-kiroku platform-mado platform-nagare; do
  check KUMI_INSTALLATION "" "$chart"
  check KUMI_INSTALLATION saas "$chart" --set global.installation=saas
  check AUTH_TRUSTED_PROXIES "" "$chart"
  check AUTH_TRUSTED_PROXIES 192.0.2.0/24 "$chart" --set global.trustedProxies=192.0.2.0/24
done

[ "$failed" = 0 ] && echo "global environment ok"
exit "$failed"
