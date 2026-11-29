# base

Everything the box needs before any service role runs. Every other playbook assumes this one has run at least once.

## What it does

1. Installs `ca-certificates`, `curl` and `gnupg`.
2. Adds Docker's apt repository in deb822 format, for the distribution and release Ansible detects, and removes the old one-line `docker.list` source.
3. Installs `docker_packages` (Docker Engine, CLI, containerd, buildx and the compose plugin), and starts and enables Docker.
4. Installs `python3-docker`, which the SDK-backed `community.docker` modules need.
5. Creates the directory skeleton for every service, with `mkdir -p` semantics: it creates what is missing and never removes or empties anything.
6. Configures `ufw` only when `manage_firewall` is true: allows the SSH port, 80 and 443, then sets default deny incoming and allow outgoing, then enables it. The order matters, so SSH is allowed before anything is denied.

## Variables

| Variable | From | Use |
|---|---|---|
| `docker_packages` | `group_vars/all/vars.yml` | packages to install |
| `traefik_dir`, `website_dir`, `seafile_dir` | `group_vars/all/vars.yml` | the directory skeleton |
| `manage_firewall` | `group_vars/all/vars.yml`, `false` | turns on the firewall tasks |

No secrets.

## Never touches

Data directories are created so they exist on a fresh box, but nothing here writes into them.

## Firewall

Turning on the firewall is the one task that can lock you out. Run it once with the provider's console open:

```bash
just base -e manage_firewall=true
```

## Run

```bash
just base        # apply
just check       # dry run of the whole box
```
