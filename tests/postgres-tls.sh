#!/bin/bash
# Asserts that every connection to Postgres that the charts write verifies the name and the CA of the server (ADR 47), and
# that the server refuses a connection without TLS. Needs helm and yq.
set -euo pipefail
cd "$(dirname "$0")/.."

failed=0
fail() { printf 'FAIL %s\n' "$1" >&2; failed=1; }

for chart in core-kura core-mamori platform-kagi platform-kanri platform-kiroku platform-mado platform-nagare; do
  rendered=$(helm template ci "charts/$chart" -f "charts/$chart/ci/ci-values.yaml")
  modes=$(grep -o 'sslmode=[a-z-]*' <<<"$rendered" | sort -u)
  [ "$modes" = sslmode=verify-full ] || fail "$chart connects with: ${modes:-no sslmode}"
  grep -q 'sslrootcert=/etc/kumi/ca/ca.crt' <<<"$rendered" || fail "$chart does not name the CA"
  missing=$(yq 'select(.kind == "Deployment" or .kind == "Job") | select(.spec.template.spec.volumes // [] |
    map(select(.configMap.name == "kumi-ca-bundle")) | length == 0) | .metadata.name' <<<"$rendered" | grep -v '^---$' || true)
  [ -z "$missing" ] || fail "$chart does not mount the CA in: $missing"
done

mode=$(helm template ci charts/kumi-provision -f charts/kumi-provision/ci/ci-values.yaml |
  yq '.. | select(tag == "!!map" and .name == "PGSSLMODE") | .value' | grep -v '^---$' | sort -u)
[ "$mode" = verify-full ] || fail "kumi-provision connects with: ${mode:-no sslmode}"

rules=$(helm template ci charts/kumi-postgres -f charts/kumi-postgres/ci/ci-values.yaml |
  yq 'select(.kind == "Cluster") | .spec.postgresql.pg_hba[0]')
[ "$rules" = "hostnossl all all all reject" ] || fail "kumi-postgres accepts a connection without TLS: first rule is $rules"

[ "$failed" = 0 ] && echo "postgres tls ok"
exit "$failed"
