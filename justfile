# justfile: running the box from this repo.
#
# Recipes run from the repo root, which is also where ansible.cfg lives, so
# Ansible finds it with no ANSIBLE_CONFIG and every path below is bare.
#
# One recipe per playbook. Adding a service means adding a role, a playbook,
# an import in site.yml and a recipe here.
#
# The apply recipes need the secrets of the service they apply, passed with
# -e @<secrets file>, a vars file only you can read. Each role asserts
# its own secrets first. `check`, `lint` and the diagnostics need SSH, not
# secrets.

# Connection details: the environment wins, then .env.local in the repo root,
# then the production box, the same defaults as inventory.yml. They are
# exported, so the playbooks and scripts/diagnose.sh see the same values.
set dotenv-filename := '.env.local'

export VM_HOST := env('VM_HOST', 'sushantgupta.cloud')
export VM_USER := env('VM_USER', 'root')
export VM_PORT := env('VM_PORT', '22')

PLAY := 'ansible-playbook'

# A clone without .local/ has no `local` module.
# Local-only recipes in .local/, never committed
mod? local '.local/justfile'

_default:
    @just --list

# ── Playbooks ─────────────────────────────────────────────────────────────────

# Install the required Ansible collections
[group('setup')]
deps:
    ansible-galaxy collection install -r requirements.yml

# Apply everything, in order. Traefik first — it owns the shared network.
[group('apply')]
[confirm('Apply the whole playbook to the live VM? [y/N]')]
all *ARGS:
    {{PLAY}} site.yml {{ARGS}}

# Dry run — shows what would change, applies nothing. Run this when unsure.
[group('apply')]
check *ARGS:
    {{PLAY}} site.yml --check --diff {{ARGS}}

# Packages, Docker Engine, directories, users, SSH and the firewall
[group('apply')]
base *ARGS:
    {{PLAY}} playbooks/base.yml {{ARGS}}

# Reverse proxy and TLS
[group('apply')]
traefik *ARGS:
    {{PLAY}} playbooks/traefik.yml {{ARGS}}

# Pass the digest from the website's release. With no digest the compose
# template falls back to :latest.
#
#   just website sha256:abc…

# Deploy the website, pinned by digest
[group('apply')]
website digest='' *ARGS:
    {{PLAY}} playbooks/website.yml \
        {{ if digest != '' { '-e website_image_digest=' + digest } else { '' } }} {{ARGS}}

# File sync
[group('apply')]
seafile *ARGS:
    {{PLAY}} playbooks/seafile.yml {{ARGS}}

# ── Checks ────────────────────────────────────────────────────────────────────

# What CI gates on: lint every role plus a syntax check of the whole playbook
[group('check')]
lint:
    ansible-lint .
    {{PLAY}} site.yml --syntax-check

# Every CI gate in one command: collections, ansible-lint, playbook syntax check
[group('check')]
ci: deps lint

# ── Diagnostics ───────────────────────────────────────────────────────────────

# Full read-only diagnostics
[group('debug')]
diagnose:
    bash scripts/diagnose.sh

# Note the escaping: `{{` opens a just interpolation, so Docker's --format needs
# its OPENING braces doubled — `{{{{.Names}}`. Closing braces are literal;
# doubling them too emits four.

# Running containers
[group('debug')]
status:
    @just _ssh 'sudo -n docker ps --format "table {{{{.Names}}\t{{{{.Status}}\t{{{{.Image}}"'

# Images only — volumes are never touched
[group('debug')]
prune:
    @just _ssh 'sudo -n docker image prune -f'

# just logs traefik | seafile | website | access
[group('debug')]
logs service:
    @just _ssh "{{ \
        if service == 'access' { 'sudo -n tail -f /root/traefik/logs/access.log' } \
        else { 'sudo -n docker logs -f ' + service } \
    }}"

# Shell on the VM
[group('debug')]
ssh:
    @just _ssh

# Seafile writes its own conf/ inside data/ and the playbook never touches it.
# This pulls those files down so they can be committed and reused when
# rebuilding a box from scratch.

# Copy Seafile's own conf files down for commit
[group('debug')]
seafile-snapshot:
    #!/usr/bin/env bash
    set -euo pipefail
    dir="roles/seafile/files/snapshots/$(date +%Y-%m-%d_%H%M%S)"
    mkdir -p "$dir"
    # One shared connection: the firewall refuses an address that opens six in 30 seconds.
    control="$(mktemp -d)"
    trap 'ssh -o ControlPath="$control/s" -O exit "$VM_USER@$VM_HOST" 2>/dev/null; rm -rf "$control"' EXIT
    box() { ssh -o ControlMaster=auto -o ControlPersist=60 -o ControlPath="$control/s" -p "$VM_PORT" "$VM_USER@$VM_HOST" "$@"; }
    for f in seahub_settings.py ccnet.conf seafile.conf seafdav.conf \
             seafevents.conf gunicorn.conf.py; do
        box "sudo -n cat /root/seafile/data/seafile/conf/$f" > "$dir/$f"
    done
    box "sudo -n cat /root/seafile/data/nginx/conf/seafile.nginx.conf" > "$dir/nginx.conf"
    echo "✓ Snapshot saved to $dir — commit it"

# One place that knows how to reach the box. Commands that read the services'
# files or use Docker run with `sudo -n` and fixed /root paths, so they work the
# same as root and as an admin user with passwordless sudo, and never prompt.
#
# CMD goes through `quote()` so it reaches ssh as a SINGLE argument. Without
# that, the local shell eats it first: `~` expands to this machine's home, `&&`
# runs the second half locally, and the quotes around a --format string are
# gone by the time the remote shell re-parses the line. With no CMD the
# interpolation is empty, which is what opens an interactive shell.

[private]
_ssh *CMD:
    ssh -t -p "$VM_PORT" "$VM_USER@$VM_HOST" {{ if CMD == '' { '' } else { quote(CMD) } }}
