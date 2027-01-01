#!/usr/bin/env bash
# scripts/verify-images.sh
#
# Every image pinned in group_vars/all/versions.yml is in GHCR and has a build
# for the box's CPU, and the website's was built by the website's own workflow.
# The Provenance check on pull requests and the deploy both run it, so a deleted
# or swapped image fails before it reaches the box.
#
#   GH_TOKEN=... GHCR_TOKEN=... scripts/verify-images.sh [versions.yml]
#
# GHCR_TOKEN reads the private packages. In CI both are the job's own token.
# WEBSITE_ONLY=1 checks only the website's image. IMAGE_DIGEST, when set, checks
# that digest for it instead of the pinned one, and COMMIT also requires that it
# was built from that commit.

set -euo pipefail

versions="${1:-group_vars/all/versions.yml}"
website_repo="${WEBSITE_REPO:-sushantg2001/Personal-Web-application}"
platform="${PLATFORM:-linux/amd64}"
accept='application/vnd.oci.image.index.v1+json, application/vnd.docker.distribution.manifest.list.v2+json, application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.v2+json'

value() { sed -n "s/^$1: *//p" "$versions" | head -n 1; }
fail() { echo "::error::$*"; exit 1; }

# registry_get REPO PATH [ACCEPT]: one request to GHCR, with a token for that package.
registry_get() {
  local auth=() token
  [ -z "${GHCR_TOKEN:-}" ] || auth=(-u "token:$GHCR_TOKEN")
  token="$(curl -fsS "${auth[@]}" "https://ghcr.io/token?scope=repository:$1:pull" | jq -r .token)" || return 1
  curl -fsSL -H "Authorization: Bearer $token" -H "Accept: ${3:-$accept}" "https://ghcr.io/v2/$1/$2"
}

check_image() {  # IMAGE DIGEST
  local repo="${1#ghcr.io/}" raw config have
  [[ "$1" =~ ^ghcr\.io/[a-z0-9._/-]+$ ]] || fail "$1 is not a ghcr.io image"
  [[ "$2" =~ ^sha256:[0-9a-f]{64}$ ]] || fail "$1: $2 is not a sha256 digest"
  raw="$(registry_get "$repo" "manifests/$2")" || fail "$1@$2 cannot be pulled"
  if jq -e .manifests >/dev/null <<<"$raw"; then
    have="$(jq -r '.manifests[].platform | "\(.os)/\(.architecture)"' <<<"$raw")"
  else
    config="$(jq -r .config.digest <<<"$raw")"
    have="$(registry_get "$repo" "blobs/$config" '*/*' | jq -r '"\(.os)/\(.architecture)"')" || fail "$1@$2: cannot read its platform"
  fi
  grep -qx "$platform" <<<"$have" || fail "$1@$2 has no $platform build"
  echo "ok  $1@$2"
}

website_digest="${IMAGE_DIGEST:-$(value website_image_digest)}"
mapfile -t keys < <(sed -n 's/^\([a-z_]*_image\): .*/\1/p' "$versions")
for key in "${keys[@]}"; do
  if [ "$key" = website_image ]; then
    check_image "$(value website_image)" "$website_digest"
  elif [ -z "${WEBSITE_ONLY:-}" ]; then
    check_image "$(value "$key")" "$(value "${key}_digest")"
  fi
done

args=(--repo "$website_repo" --signer-workflow "$website_repo/.github/workflows/image.yml")
[ -z "${COMMIT:-}" ] || args+=(--source-digest "$COMMIT")
gh attestation verify "oci://$(value website_image)@$website_digest" "${args[@]}"
echo "ok  the website's image was built by its own workflow"
