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

Every change is a pull request, checked by CI and squash-merged by the maintainer. A merge changes nothing on the box. Merged changes collect in a release pull request that lists what the next deploy will change, and merging it creates a draft release.

The maintainer's signed tag on that release starts the deploy:

1. The tag, its release and CI on its commit are checked, and the services that changed since the last published release are worked out.
2. A read-only preview against the box is shown, and the maintainer approves once.
3. Each changed service is applied in order, and its smoke checks run.
4. A service that fails goes back to the last published release, and the others keep the new one.
5. When everything passes, the draft is published as the release.

Every release says how its deploy went: a short summary in the release notes, and the full report attached as `deploy-report.md`. A failed deploy keeps its report on its draft release.

The deploy workflow is in place and is switched on once the box and the GitHub settings are ready. Until then the maintainer applies changes from a laptop.

A website release opens a pull request here by itself, titled `feat(website): deploy <version>`, that moves the website's image digest in `group_vars/all/versions.yml`. The image's attestation is verified first. The maintainer reviews and merges it like any other, and it goes live with the next release.

Every night a read-only check compares the box with the last published release, and a failed run is the alert that something was changed by hand.

`just --list` shows every recipe. `just ci` runs the same checks as CI.

## More

- [CONTRIBUTING.md](CONTRIBUTING.md): how changes are made and merged
- [SECURITY.md](SECURITY.md): how to report a security issue

## License

[MIT](LICENSE)
