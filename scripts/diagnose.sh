#!/usr/bin/env bash
# scripts/diagnose.sh
# Read-only diagnostics. Changes nothing on the VM.
#
# Run it with `just diagnose`, which passes VM_HOST, VM_USER and VM_PORT, the
# same connection details the playbooks use.

set -euo pipefail

: "${VM_HOST:?Run this with just diagnose}" "${VM_USER:?Run this with just diagnose}" "${VM_PORT:?Run this with just diagnose}"

# Every remote command runs as root through `sudo -n`, fed to bash on stdin, so
# the script works the same as root and as an admin user with passwordless sudo,
# and never prompts. Paths are fixed under /root, where the services live.
#
# They share one connection: the firewall refuses an address that opens six in
# 30 seconds.
control="$(mktemp -d)"
trap 'ssh -o ControlPath="$control/s" -O exit "${VM_USER}@${VM_HOST}" 2>/dev/null; rm -rf "$control"' EXIT
rsh() {
  ssh -o ControlMaster=auto -o ControlPersist=60 -o ControlPath="$control/s" \
    -p "${VM_PORT}" "${VM_USER}@${VM_HOST}" 'sudo -n bash -s' <<<"$1"
}

BLUE='\033[0;34m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; NC='\033[0m'
log()  { echo -e "${BLUE}[→]${NC} $1"; }
ok()   { echo -e "${GREEN}[✓]${NC} $1"; }
warn() { echo -e "${YELLOW}[!]${NC} $1"; }

echo ""
echo "══════════════════════════════════════════════"
echo "  Traefik + Seafile Diagnostics"
echo "══════════════════════════════════════════════"

echo ""
log "Container status:"
rsh 'docker ps --format "table {{.Names}}\t{{.Status}}\t{{.Image}}"'

echo ""
log "Containers on traefik-public network:"
rsh 'docker network inspect traefik-public --format "{{range .Containers}}  {{.Name}}{{println}}{{end}}" 2>/dev/null || echo "  traefik-public network not found"'

echo ""
log "Traefik last 30 log lines:"
rsh 'docker logs traefik --tail 30 2>&1'

echo ""
log "SSL certificate status:"
# shellcheck disable=SC2016  # expanded by the remote shell
rsh 'ACME=/root/traefik/letsencrypt/acme.json
if [ ! -f "$ACME" ]; then
    echo "  acme.json does not exist"
elif [ ! -s "$ACME" ]; then
    echo "  acme.json is EMPTY — no certs provisioned yet"
else
    echo "  acme.json size: $(wc -c < "$ACME") bytes"
    echo "  Permissions: $(stat -c "%a %U" "$ACME")"
    echo "  Domains:"
    cat "$ACME" | python3 -c "
import json,sys
try:
    d = json.load(sys.stdin)
    certs = d.get(\"letsencrypt\",{}).get(\"Certificates\",[])
    for c in certs:
        print(\"   \", c[\"domain\"][\"main\"])
    if not certs:
        print(\"    none yet\")
except Exception as e:
    print(\"    parse error:\", e)
"
fi'

echo ""
log "Hostname references in Seafile config files:"
# shellcheck disable=SC2016  # expanded by the remote shell
rsh '
    echo "  seahub_settings.py:"
    grep -E "SERVICE_URL|FILE_SERVER_ROOT|SITE_BASE" \
        /root/seafile/data/seafile/conf/seahub_settings.py 2>/dev/null \
        | sed "s/^/    /" || echo "    (not found)"

    echo "  ccnet.conf (conf/):"
    grep "SERVICE_URL" \
        /root/seafile/data/seafile/conf/ccnet.conf 2>/dev/null \
        | sed "s/^/    /" || echo "    (not found)"

    echo "  ccnet.conf (ccnet/):"
    grep "SERVICE_URL" \
        /root/seafile/data/seafile/ccnet/ccnet.conf 2>/dev/null \
        | sed "s/^/    /" || echo "    (not found)"

    echo "  nginx configs:"
    for conf in $(find /root/seafile/data/nginx -name "*.conf" 2>/dev/null); do
        MATCH=$(grep -n "server_name\|sushantgupta" "$conf" 2>/dev/null || true)
        if [ -n "$MATCH" ]; then
            echo "    $conf:"
            echo "$MATCH" | sed "s/^/      /"
        fi
    done
'

echo ""
log "Ports 80 and 443:"
rsh 'ss -tlnp | grep -E ":80 |:443 " || echo "  Nothing listening"'

echo ""
log "Local images available:"
rsh '
    echo "  /root/seafile/images/:"
    ls -lh /root/seafile/images/ 2>/dev/null | sed "s/^/    /" || echo "    (empty)"
    echo "  /root/traefik/images/:"
    ls -lh /root/traefik/images/ 2>/dev/null | sed "s/^/    /" || echo "    (empty)"
'

echo ""
log "Docker version:"
rsh 'docker version --format "  Client: {{.Client.Version}}  Server: {{.Server.Version}}"'

echo ""
echo "══════════════════════════════════════════════"
echo "  Done."
echo "══════════════════════════════════════════════"