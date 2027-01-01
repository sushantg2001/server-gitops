# traefik

The reverse proxy and TLS for every service. It must run before any service that publishes a route, because it creates the `traefik-public` network the others join as `external`.

## What it does

1. Asserts `traefik_dashboard_password_hash` is set, except under `--check`.
2. Writes `docker-compose.yml` and copies `traefik.yml`. A change to either restarts Traefik, since `traefik.yml` is static configuration read only at startup.
3. Copies `config/dynamic.yml`, which Traefik's file provider reloads by itself.
4. Writes `config/auth.yml` from `templates/auth.yml.j2`, with mode `0600` and `no_log`. It holds the dashboard's basic-auth user.
5. Makes sure `letsencrypt/acme.json` exists with mode `0600`, without truncating it. Traefik refuses to start if it is readable by others.
6. Pulls the image pinned in `group_vars/all/versions.yml` if the box does not have it, through [`pull_images`](../pull_images/README.md).
7. Starts the project.

## Files

| File | On the box | Notes |
|---|---|---|
| `templates/docker-compose.yml.j2` | `traefik/docker-compose.yml` | ports 80 and 443, the Docker socket read-only, creates `traefik-public` |
| `files/traefik.yml` | `traefik/traefik.yml` | entrypoints, HTTP to HTTPS redirect, Let's Encrypt HTTP-01, Docker and file providers, `exposedByDefault: false` |
| `files/config/dynamic.yml` | `traefik/config/dynamic.yml` | `secure-headers` and `www-redirect` middlewares, the dashboard router |
| `templates/auth.yml.j2` | `traefik/config/auth.yml` | the `dashboard-auth` middleware |

## Variables and secrets

| Name | From |
|---|---|
| `traefik_dir`, `domain` | `group_vars/all/vars.yml` |
| `traefik_dashboard_password_hash` | passed in when the role is applied. Literal `$` signs, no `$$` escaping |

## Never touches

`letsencrypt/` beyond the mode of `acme.json`. The certificates live there.

## Run

```bash
just traefik -e @/tmp/traefik-secrets.yml   # a vars file only you can read
just logs traefik
just logs access     # the access log
```
