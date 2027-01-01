#!/usr/bin/env bash
# tests/render-compose.sh
#
# Renders every compose file with the test values and has Docker Compose
# validate each one: a template that renders to an invalid file fails here, not
# on the box. Needs ansible-playbook and docker.

set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT

ansible-playbook -i tests/inventory.yml tests/render.yml \
  -e @tests/overrides.yml -e @tests/fake-secrets.yml -e "out=$out" >/dev/null

for service in traefik website seafile; do
  docker compose --project-directory "$out/$service" config --quiet
  echo "ok  $service compose file"
done
