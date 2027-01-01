#!/usr/bin/env bash
# scripts/box-state.sh
#
# Compare what runs on the box with the release in this checkout: every
# container is up and runs its pinned image. It asks the
# fixed helper the CI check user may run, which prints each container's image,
# state and health and nothing else.
#
#   scripts/box-state.sh [--fail-on-change] [versions.yml]
#
# Needs VM_HOST, VM_USER and VM_PORT, and a login (opkssh) already in place.
# Writes a summary to $GITHUB_STEP_SUMMARY when it is set.

set -euo pipefail

fail_on_change=0
if [ "${1:-}" = "--fail-on-change" ]; then fail_on_change=1; shift; fi
versions="${1:-group_vars/all/versions.yml}"

: "${VM_HOST:?}" "${VM_USER:?}"
VM_PORT="${VM_PORT:-22}"

value() { sed -n "s/^$1: *//p" "$versions" | head -n 1; }
# container:the name of its image in versions.yml
containers=(traefik:traefik website:website seafile:seafile seafile-mysql:mariadb seafile-memcached:memcached)

state="$(ssh -p "$VM_PORT" -o BatchMode=yes "$VM_USER@$VM_HOST" sudo -n /usr/local/sbin/gitops-state)"

changes=0
lines=()
note() { lines+=("- $1"); }

for entry in "${containers[@]}"; do
  name="${entry%%:*}"
  key="${entry#*:}"
  want_image="$(value "${key}_image")@$(value "${key}_image_digest")"
  line="$(grep -E "^container /$name " <<<"$state" || true)"
  if [ -z "$line" ]; then
    note "**change:** $name is not on the box"; changes=$((changes + 1)); continue
  fi
  if ! grep -q 'state=running' <<<"$line"; then
    note "**change:** $name is not running ($line)"; changes=$((changes + 1)); continue
  fi
  have_image="$(sed -n 's/.* image=\([^ ]*\) .*/\1/p' <<<"$line")"
  if [ "$have_image" != "$want_image" ]; then
    note "**change:** $name runs $have_image, the release pins $want_image"; changes=$((changes + 1)); continue
  fi
  note "$name is running as the release says"
done
note "firewall: $(grep -E '^ufw ' <<<"$state" | cut -d' ' -f2-)"

{
  echo "### Containers on the box against this release"
  echo
  printf '%s\n' "${lines[@]}"
} | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"

if [ "$fail_on_change" -eq 1 ] && [ "$changes" -gt 0 ]; then
  echo "::error::The containers differ from the release in $changes place(s)." >&2
  exit 1
fi
