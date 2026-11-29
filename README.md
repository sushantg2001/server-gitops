# server-gitops

The configuration of my VPS as Ansible playbooks. Each service is a role, run as a Docker Compose project on the box and applied over SSH.

## What runs on the box

| Service | Hostname | Role |
|---|---|---|
| Base system: packages, Docker, directories, optional firewall | | [`roles/base`](roles/base/README.md) |
| Traefik: reverse proxy and TLS | `traefik.sushantgupta.cloud` (dashboard) | [`roles/traefik`](roles/traefik/README.md) |
| Website | `sushantgupta.cloud`, `www.` redirects | [`roles/website`](roles/website/README.md) |
| Seafile Pro: file sync | `storage.sushantgupta.cloud` | [`roles/seafile`](roles/seafile/README.md) |

## How a change goes live

Every change is a pull request, checked by CI and squash-merged by the maintainer. Merged changes collect in a release pull request that lists them. For now the maintainer applies a merged change to the box from a laptop. Deploys from a signed release tag replace that as the setup is built.

`just --list` shows every recipe. `just ci` runs the same checks as CI.

## More

- [CONTRIBUTING.md](CONTRIBUTING.md): how changes are made and merged
- [SECURITY.md](SECURITY.md): how to report a security issue

## License

[MIT](LICENSE)
