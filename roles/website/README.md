# website

Runs the website image from GHCR behind Traefik. The image is built, attested and scanned in [Personal-Web-application](https://github.com/sushantg2001/Personal-Web-application).

## What it does

1. Logs in to GHCR, only when `ghcr_token` is given. Without it, the box uses whatever credentials it already has, which is nothing for a public image.
2. Writes `docker-compose.yml` from `templates/docker-compose.yml.j2`.
3. Starts the project with `pull: missing`. A digest names its content exactly, so once the image is present there is nothing to fetch, and a repeat run changes nothing.
4. Recreates the container only when the compose file changed, which is when the digest moved.
5. Prunes dangling images left by the deploy.

## Routing

`sushantgupta.cloud` and `www.sushantgupta.cloud`, on `websecure`, with the `secure-headers@file` and `www-redirect@file` middlewares. `www` is redirected permanently to the apex. The container listens on port 80.

## Variables

| Variable | From | Use |
|---|---|---|
| `website_image` | `group_vars/all/vars.yml` | `ghcr.io/sushantg2001/website` |
| `website_image_digest` | `-e` from the caller, or `just website sha256:...` | the digest to run. Without one the compose file uses `:latest` |
| `ghcr_username`, `ghcr_token` | optional | GHCR login for a private package |
| `website_dir`, `domain` | `group_vars/all/vars.yml` | |

No secrets when the package is public.

## Run

```bash
just website sha256:<digest>
just logs website
```
