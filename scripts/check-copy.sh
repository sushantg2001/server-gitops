#!/usr/bin/env bash
# scripts/check-copy.sh: a copied image is there under the expected digest, and
# only someone with a token can pull it.
#
#   GHCR_TOKEN=... scripts/check-copy.sh ghcr.io/owner/name sha256:...

set -euo pipefail
image="$1"
digest="$2"
repo="${image#ghcr.io/}"

# ask [curl login args]: the HTTP status of a request for the image.
ask() {
  local token
  token="$(curl -fsS "$@" "https://ghcr.io/token?scope=repository:$repo:pull" 2>/dev/null | jq -r '.token // empty')" || true
  curl -sS -o /dev/null -w '%{http_code}' -H "Authorization: Bearer ${token:-none}" \
    -H 'Accept: application/vnd.oci.image.index.v1+json, application/vnd.docker.distribution.manifest.list.v2+json, application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.v2+json' \
    "https://ghcr.io/v2/$repo/manifests/$digest"
}

[ "$(ask -u "token:$GHCR_TOKEN")" = 200 ] || { echo "::error::$image@$digest is not in GHCR"; exit 1; }
echo "ok  $image@$digest is there"
if [ "$(ask)" = 200 ]; then
  echo "::error::$image is public. Make it private in the package's settings, then run this again."
  exit 1
fi
echo "ok  it is private"
