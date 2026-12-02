#!/usr/bin/env bash
# scripts/verify-images.sh
#
# Every image pinned in group_vars/all/versions.yml exists and pulls
# anonymously for the box's CPU (a registry request, so it needs only curl and jq), and the website's was built by the website's
# release workflow. The Provenance check on pull requests and the deploy both
# run it, so a deleted or swapped image fails before it reaches the box.
#
#   GH_TOKEN=... scripts/verify-images.sh [versions.yml]
#
# IMAGE_DIGEST, when set, checks that digest instead of the one in versions.yml.
# COMMIT, when set, also requires that the image was built from that commit.

set -euo pipefail

versions="${1:-group_vars/all/versions.yml}"
website_repo="${WEBSITE_REPO:-sushantg2001/Personal-Web-application}"
platform="${PLATFORM:-linux/amd64}"

value() { sed -n "s/^$1: *//p" "$versions" | head -n 1; }

image="$(value website_image)"
digest="${IMAGE_DIGEST:-$(value website_image_digest)}"

[[ "$image" =~ ^ghcr\.io/[a-z0-9._/-]+$ ]] || { echo "::error::website_image is not a ghcr.io image: $image"; exit 1; }
[[ "$digest" =~ ^sha256:[0-9a-f]{64}$ ]] || { echo "::error::website_image_digest is not a sha256 digest: $digest"; exit 1; }
ref="$image@$digest"

echo "== $ref exists and has a $platform build"
registry="${image%%/*}"
repo="${image#*/}"
token="$(curl -fsS "https://$registry/token?scope=repository:$repo:pull" | jq -r .token)"
raw="$(curl -fsS -H "Authorization: Bearer $token" \
  -H 'Accept: application/vnd.oci.image.index.v1+json, application/vnd.docker.distribution.manifest.list.v2+json, application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.v2+json' \
  "https://$registry/v2/$repo/manifests/$digest")" \
  || { echo "::error::$ref cannot be pulled anonymously"; exit 1; }
if jq -e '.manifests' >/dev/null <<<"$raw"; then
  os="${platform%/*}"
  arch="${platform#*/}"
  jq -e --arg os "$os" --arg arch "$arch" \
    '.manifests[] | select(.platform.os == $os and .platform.architecture == $arch)' \
    >/dev/null <<<"$raw" || { echo "::error::$ref has no $platform build"; exit 1; }
fi
echo "ok"

echo "== $ref was built by the website's release workflow"
args=(--repo "$website_repo" --signer-workflow "$website_repo/.github/workflows/image.yml")
[ -z "${COMMIT:-}" ] || args+=(--source-digest "$COMMIT")
gh attestation verify "oci://$ref" "${args[@]}"
echo "ok"
