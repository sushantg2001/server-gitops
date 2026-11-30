# base

Everything the box needs before any service role runs. Every other playbook assumes this one has run at least once.

## What it does

1. Installs `ca-certificates`, `curl` and `gnupg`.
2. Adds Docker's apt repository in deb822 format, for the distribution and release Ansible detects, and removes the old one-line `docker.list` source.
3. Installs `docker_packages` (Docker Engine, CLI, containerd, buildx and the compose plugin), and starts and enables Docker.
4. Installs `python3-docker`, which the SDK-backed `community.docker` modules need.
5. Creates the directory skeleton for every service, with `mkdir -p` semantics: it creates what is missing and never removes or empties anything.
6. Configures `ufw` only when `manage_firewall` is true: rate-limits the SSH port, allows 80 and 443, then sets default deny incoming and allow outgoing, then enables it. The order matters, so SSH is allowed before anything is denied.
7. Sets up who may log in:
   - the admin user, with the keys in `admin_ssh_public_keys` and passwordless sudo
   - a `deploy` user for CI's apply jobs, with passwordless sudo
   - a `check` user for CI's preview and drift jobs, with no sudo and no Docker, which reads only configuration that holds no secret and may run one fixed helper that prints each container's image and state
   - opkssh, pinned to a release and its sha256, so CI logs in with a short-lived key tied to GitHub's token for its job and no SSH key is stored anywhere
8. Hardens sshd only when `manage_ssh_hardening` is true: no root login, no passwords, no keyboard-interactive login, and only the three users above.

## Variables

| Variable | From | Use |
|---|---|---|
| `docker_packages` | `group_vars/all/vars.yml` | packages to install |
| `traefik_dir`, `website_dir`, `seafile_dir` | `group_vars/all/vars.yml` | the directory skeleton |
| `manage_firewall` | `group_vars/all/vars.yml`, `false` | turns on the firewall tasks |
| `manage_ssh_hardening` | `group_vars/all/vars.yml`, `false` | turns on the sshd hardening |
| `admin_user`, `admin_ssh_public_keys` | `group_vars/all/vars.yml`, empty | the admin login, required before the play runs |
| `ci_repo`, `ci_deploy_user`, `ci_check_user`, `ci_logins` | `group_vars/all/vars.yml` | which GitHub environment may log in as which user |
| `opkssh_version`, `opkssh_sha256` | `group_vars/all/vars.yml` | the pinned opkssh release |
| `gitops_readonly` | `group_vars/all/vars.yml`, `false` | skips this whole role in a read-only run |

No secrets. The admin keys are public keys.

## Never touches

Data directories are created so they exist on a fresh box, but nothing here writes into them.

## Firewall

Turning on the firewall is the one task that can lock you out. Run it once with the provider's console open:

```bash
just base -e manage_firewall=true
```

## SSH hardening

Turning on the sshd hardening is the other task that can lock you out. Run the play once without it, log in as the admin user from a second terminal, and only then turn it on with the provider's console open:

```bash
just base -e manage_ssh_hardening=true
```

## Run

```bash
just base        # apply
just check       # dry run of the whole box
```
