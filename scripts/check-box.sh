#!/usr/bin/env bash
# scripts/check-box.sh
#
# A read-only dry run against the box, as the CI check user: what would change,
# applies nothing. The deploy runs it as the preview before I approve, and the
# nightly drift check runs it against the last release.
#
#   scripts/check-box.sh [--tags traefik,website] [--fail-on-change]
#
# The check user has no sudo and no Docker, so a read-only run (gitops_readonly)
# compares the managed files that hold no secret. It cannot see packages, users,
# the firewall rules, the files rendered from secrets or the containers: the
# summary says so, and scripts/box-state.sh compares the containers.
#
# Needs VM_HOST, VM_USER and VM_PORT, and a login (opkssh) already in place.
# Writes a summary to $GITHUB_STEP_SUMMARY and `changed=N` to $GITHUB_OUTPUT
# when they are set.

set -euo pipefail

tags=""
fail_on_change=0
while [ "$#" -gt 0 ]; do
  case "$1" in
    --tags) tags="${2:?--tags needs a list}"; shift 2 ;;
    --fail-on-change) fail_on_change=1; shift ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done

log="$(mktemp)"
trap 'rm -f "$log"' EXIT

args=(site.yml --check --diff -e gitops_readonly=true)
[ -z "$tags" ] || args+=(--tags "$tags")

# tee succeeds even when ansible-playbook fails, so read ansible-playbook's own status.
set +e
ansible-playbook "${args[@]}" 2>&1 | tee "$log"
status="${PIPESTATUS[0]}"
set -e

recap="$(grep -E '^[^ ]+ +: ok=' "$log" || true)"
sum() { printf '%s\n' "$recap" | grep -oE "$1=[0-9]+" | cut -d= -f2 | awk '{ n += $1 } END { print n + 0 }'; }
changed="$(sum changed)"
failed="$(sum failed)"
unreachable="$(sum unreachable)"

summary="${GITHUB_STEP_SUMMARY:-/dev/null}"
{
  echo "### Read-only check of the box${tags:+ ($tags)}"
  echo
  echo "- **Would change:** $changed"
  echo "- **Failed:** $failed, **unreachable:** $unreachable"
  echo "- **Not compared:** the files rendered from secrets, packages, users, sudo, the firewall rules and the containers, which the check user cannot read. The containers are compared separately."
  if [ "$changed" -gt 0 ]; then
    echo
    echo '```diff'
    # The diff and task lines, cut to what a summary can hold.
    grep -vE '^(PLAY|TASK|$)' "$log" | head -c 60000
    echo '```'
  fi
} >> "$summary"

[ -z "${GITHUB_OUTPUT:-}" ] || echo "changed=$changed" >> "$GITHUB_OUTPUT"

if [ "$status" -ne 0 ] || [ "$failed" -gt 0 ] || [ "$unreachable" -gt 0 ]; then
  echo "::error::The check could not finish: ansible-playbook exited $status." >&2
  exit 1
fi
if [ "$fail_on_change" -eq 1 ] && [ "$changed" -gt 0 ]; then
  echo "::error::The box differs from the release in $changed place(s). See the summary." >&2
  exit 1
fi
