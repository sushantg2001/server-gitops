#!/usr/bin/env bash
# tests/smoke.sh
#
# A few requests per service, to confirm it answers as expected. Each check
# belongs to one service, so a deploy can tell which service to roll back.
#
#   tests/smoke.sh traefik website seafile     the services to check, in order
#   tests/smoke.sh                             all of them
#
#   MODE=live    the real hostnames, with real DNS and TLS (the default)
#   MODE=local   the runner: every hostname resolves to 127.0.0.1, and the
#                certificate is Traefik's default one, so it is not verified
#   DOMAIN       the domain the hostnames hang off (sushantgupta.cloud)
#   SMOKE_FAIL   a service name: that service's check fails on purpose, to
#                prove that a failed check puts only that service back

# shellcheck disable=SC2329  # the check_* functions are called by name
set -uo pipefail

MODE="${MODE:-live}"
DOMAIN="${DOMAIN:-sushantgupta.cloud}"
SMOKE_FAIL="${SMOKE_FAIL:-none}"

tries=12   # a service that was just recreated can take a few seconds to answer
delay=5

curl_args=(--silent --show-error --max-time 10 --output /dev/null)
if [ "$MODE" = local ]; then
  curl_args+=(--insecure
    --resolve "$DOMAIN:443:127.0.0.1"
    --resolve "www.$DOMAIN:443:127.0.0.1"
    --resolve "traefik.$DOMAIN:443:127.0.0.1"
    --resolve "storage.$DOMAIN:443:127.0.0.1")
fi

failures=0
fail() { printf 'FAIL  %s\n' "$*"; failures=$((failures + 1)); }
pass() { printf 'ok    %s\n' "$*"; }

# status URL [extra curl args]: the HTTP status, retried until the host answers.
status() {
  local code i
  for ((i = 1; i <= tries; i++)); do
    code="$(curl "${curl_args[@]}" --write-out '%{http_code}' "$@" 2>/dev/null || true)"
    [ -n "$code" ] && [ "$code" != 000 ] && break
    sleep "$delay"
  done
  printf '%s' "${code:-000}"
}

headers() {  # URL: the response headers, lower-cased
  local i out
  for ((i = 1; i <= tries; i++)); do
    out="$(curl "${curl_args[@]}" --dump-header - "$1" 2>/dev/null | tr '[:upper:]' '[:lower:]' | tr -d '\r' || true)"
    [ -n "$out" ] && break
    sleep "$delay"
  done
  printf '%s' "$out"
}

expect_status() {  # label expected-regex actual
  if [[ "$3" =~ $2 ]]; then pass "$1 answers $3"; else fail "$1 answered $3, expected $2"; fi
}

check_traefik() {
  expect_status "the dashboard without credentials" '^401$' "$(status "https://traefik.$DOMAIN/")"
}

check_website() {
  local h
  expect_status "https://$DOMAIN" '^200$' "$(status "https://$DOMAIN/")"
  h="$(headers "https://$DOMAIN/")"
  for header in 'strict-transport-security:' 'x-content-type-options: nosniff' 'x-frame-options: sameorigin' 'referrer-policy:'; do
    if grep -q "^$header" <<<"$h"; then pass "header $header"; else fail "header $header is missing"; fi
  done
  expect_status "https://www.$DOMAIN" '^(301|308)$' "$(status "https://www.$DOMAIN/")"
  if grep -qi "^location: https://$DOMAIN" <<<"$(headers "https://www.$DOMAIN/")"; then
    pass "www redirects to the apex"
  else
    fail "www does not redirect to https://$DOMAIN"
  fi
}

# Seafile is not run on the runner: through Traefik it answers, or the route is
# missing (404) or its container is down (502, 503).
check_seafile() {
  expect_status "https://storage.$DOMAIN" '^(200|301|302|401|403)$' "$(status "https://storage.$DOMAIN/")"
}

services=("$@")
[ "${#services[@]}" -gt 0 ] || services=(traefik website seafile)

for service in "${services[@]}"; do
  printf '== %s\n' "$service"
  case "$service" in
    traefik | website | seafile) "check_$service" ;;
    base) printf 'ok    nothing to check\n' ;;
    *) fail "no smoke check for $service" ;;
  esac
  if [ "$SMOKE_FAIL" = "$service" ]; then
    fail "$service was told to fail (SMOKE_FAIL)"
  fi
done

[ "$failures" -eq 0 ] && echo "all smoke checks passed" && exit 0
echo "$failures smoke check(s) failed"
exit 1
