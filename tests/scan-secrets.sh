#!/usr/bin/env bash
# tests/scan-secrets.sh
#
# Fails when a tracked file looks like it holds a real secret: a private key, a
# GitHub or AWS token, or a password hash. The fake values in tests/ are exempt.
# This is a backstop for the rule that nothing secret is ever committed.

set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

# shellcheck disable=SC2016  # the dollar signs are regex text, not expansions
patterns=(
  '-----BEGIN [A-Z ]*PRIVATE KEY-----'
  'gh[pousr]_[A-Za-z0-9]{36,}'
  'github_pat_[A-Za-z0-9_]{20,}'
  'AKIA[0-9A-Z]{16}'
  '\$2[aby]\$[0-9]{2}\$[./A-Za-z0-9]{53}'
  '\$apr1\$[./A-Za-z0-9]{8}\$[./A-Za-z0-9]{22}'
)

found=0
for pattern in "${patterns[@]}"; do
  if git grep -nIE -e "$pattern" -- . ':!tests/'; then
    found=1
  fi
done

if [ "$found" -ne 0 ]; then
  echo "::error::A tracked file looks like it holds a secret. Rotate it if it is real, then remove it." >&2
  exit 1
fi
echo "ok  no secrets found"
