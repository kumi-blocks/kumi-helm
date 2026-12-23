#!/bin/bash
# Asserts how the service charts mount the license package (ADR 39), with Kanri's registry (kafka) and with the
# tenants file of a BYOC installation. Needs helm, jq and yq.
set -euo pipefail
cd "$(dirname "$0")/.."

# Prints, for each pod of the chart, the env and the mounts that come from the license package.
read_package() {
  helm template ci "charts/$1" -f "charts/$1/ci/$2-values.yaml" "${@:3}" | yq -o json -I 0 'select(.kind == "Deployment" or .kind == "Job")' | jq -cS '
    .spec.template.spec as $pod | $pod.containers[0] as $c
    | [$pod.volumes[] | select(.secret.secretName == "kumi-license")] as $volumes
    | {kind,
       env: ([$c.env[] | select(.name | test("^(LICENSE_|TENANCY_)")) | {key: .name, value}] | from_entries),
       volumes: [$volumes[].secret.items[].key] | sort,
       mounts: [$c.volumeMounts[] | select(.name as $n | any($volumes[]; .name == $n)) | [.mountPath, .subPath]],
       count: ($volumes | length)}'
}

failed=0
# check <name> <env, one NAME=value per word> <keys> <chart> <values file> [helm args]: every pod that mounts the
# package must have exactly this env and these keys, in one volume mounted without subPath.
check() {
  local name=$1 env=$2 keys=$3 got want
  shift 3
  got=$(read_package "$@")
  want=$(jq -cS --arg env "$env" --arg keys "$keys" '{kind,
    env: ($env | split(" ") | map(split("=") | {key: .[0], value: .[1]}) | from_entries),
    volumes: ($keys | split(" ")), mounts: [["/etc/kumi/license", null]], count: 1}' <<<"$got")
  if [ -z "$got" ] || [ "$got" != "$want" ]; then
    printf 'FAIL %s\nwant %s\ngot  %s\n' "$name" "$want" "$got" >&2
    failed=1
  fi
}

license=LICENSE_FILE=/etc/kumi/license/license.jwt
dev=LICENSE_DEV_TRUSTED_KEYS_FILE=/etc/kumi/license/trusted_keys.json
kafka=TENANCY_FEED=kafka
file="TENANCY_FEED=file TENANCY_FEED_FILE=/etc/kumi/license/tenants.json"
for chart in core-kura core-mamori platform-nagare; do
  check "$chart, kafka" "$license $kafka" "license.jwt" "$chart" ci
  check "$chart, file" "$license $file" "license.jwt tenants.json" "$chart" byoc
  check "$chart, development keys" "$license $dev $kafka" "license.jwt trusted_keys.json" "$chart" ci --set license.devTrustedKeys=true
done
check "platform-kiroku, file" "$file" "tenants.json" platform-kiroku byoc
check "platform-mado, file" "$file" "tenants.json" platform-mado byoc --set migrations.enabled=false

[ "$failed" = 0 ] && echo "license package ok"
exit "$failed"
