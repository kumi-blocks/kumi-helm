#!/usr/bin/env bash
set -euo pipefail

registry=$1
dist=$2
mkdir -p "$dist"

for chart in charts/*/; do
  name=$(awk '/^name:/ {print $2}' "$chart/Chart.yaml")
  version=$(awk '/^version:/ {print $2}' "$chart/Chart.yaml")
  if out=$(helm show chart "$registry/$name" --version "$version" 2>&1); then
    echo "$name $version already published"
    continue
  fi
  if ! grep -q ": not found" <<<"$out"; then
    echo "$out" >&2
    exit 1
  fi
  helm package "$chart" -d "$dist" >/dev/null
  helm push "$dist/$name-$version.tgz" "$registry"
done
