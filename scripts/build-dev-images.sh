#!/usr/bin/env bash
# Builds the service images on the dev environment from the synced workspace, with each repo's own Dockerfile
# (the Go ones fetch the kumi-labs modules with the gh token as a BuildKit secret), and pushes them to GHCR as
# ghcr.io/kumi-labs/<image>:dev-<sha>, until the CD pipeline (KUM-72) does it. Writes the tags to
# environments/dev/images.mk. Usage: DEV_HOST=<ssh alias> scripts/build-dev-images.sh <workspace> [image...]
set -euo pipefail

: "${DEV_HOST:?set DEV_HOST to the ssh alias of the dev environment}"
WORKSPACE=$(cd "${1:?usage: build-dev-images.sh <workspace> [image...]}" && pwd)
shift
DEV_DIR=${DEV_DIR:-kumi}
REGISTRY=${REGISTRY:-ghcr.io/kumi-labs}
HERE=$(cd "$(dirname "$0")/.." && pwd)
TAGS_FILE="$HERE/environments/dev/images.mk"

source_dir() {
  case $1 in
    edge-envoy) echo services/edge-torii ;;
    dev-issuer) echo tools/dev-issuer ;;
    core-kura | platform-hashira | edge-torii | platform-kagi) echo "services/$1" ;;
    *) echo "unknown image $1" >&2; return 1 ;;
  esac
}
IMAGES=("$@")
[ ${#IMAGES[@]} -gt 0 ] || IMAGES=(core-kura platform-hashira edge-torii edge-envoy platform-kagi dev-issuer)

build_cmd() {
  local image=$1 tag=$2 ref="$REGISTRY/$1:$2"
  local secret="--secret id=github_token,env=GITHUB_TOKEN --build-arg VERSION=$tag"
  case $image in
    edge-envoy) echo "docker build $secret --target envoy -t $ref services/edge-torii" ;;
    platform-kagi) echo "docker build -t $ref services/platform-kagi" ;;
    dev-issuer) echo "docker build -t $ref tools/dev-issuer" ;;
    *) echo "docker build $secret --target service -t $ref services/$image" ;;
  esac
}

make -s -C "$WORKSPACE" dev-sync DEV_HOST="$DEV_HOST" DEV_DIR="$DEV_DIR"

user=$(gh api user -q .login)
gh auth token | ssh "$DEV_HOST" "docker login ghcr.io -u $user --password-stdin" >/dev/null

touch "$TAGS_FILE"
for image in "${IMAGES[@]}"; do
  src=$(source_dir "$image")
  sha=$(git -C "$WORKSPACE/$src" rev-parse --short=7 HEAD)
  dirty=$(git -C "$WORKSPACE/$src" status --porcelain | wc -l | tr -d ' ')
  tag="dev-$sha"
  [ "$dirty" = 0 ] || tag="$tag-dirty"
  echo "== $image:$tag"
  gh auth token | ssh "$DEV_HOST" "cd $DEV_DIR && GITHUB_TOKEN=\$(cat) $(build_cmd "$image" "$tag")"
  for attempt in 1 2 3 4 5; do
    ssh "$DEV_HOST" "docker push -q $REGISTRY/$image:$tag" </dev/null && break
    [ "$attempt" = 5 ] && exit 1
    echo "push failed, retrying ($attempt)" >&2
    sleep $((attempt * 10))
  done
  var="TAG_$(echo "$image" | tr 'a-z-' 'A-Z_')"
  grep -v "^$var " "$TAGS_FILE" > "$TAGS_FILE.tmp" || true
  echo "$var := $tag" >> "$TAGS_FILE.tmp"
  sort "$TAGS_FILE.tmp" > "$TAGS_FILE" && rm "$TAGS_FILE.tmp"
done
