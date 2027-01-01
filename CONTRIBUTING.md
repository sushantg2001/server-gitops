# Contributing

This repo is the configuration of one VPS. Every change comes through a pull request.

## Making a change

1. Branch off `main` as `<type>/<slug>`, for example `fix/seafile-healthcheck` or `feat/traefik-v3`. The types are `feat`, `fix`, `perf`, `refactor`, `test`, `docs`, `build`, `ci`, `chore`, `style` and `revert`.
2. Make the change, and update the docs it affects in the same pull request: the role's `README.md` or the root `README.md`.
3. Run `just ci`. It runs the same checks as CI.
4. Open a pull request titled `type(scope): summary`, for example `fix(seafile): wait for the database`. CI checks the title and the branch name. The title becomes the commit on `main`, and it decides the next version: `feat` is a minor release, `fix` a patch, and `!` or a `BREAKING CHANGE:` footer a major one. Other types release nothing.
5. CI must pass. `ci.yml` runs three checks, and none of them reaches the box or holds a secret:
   - `Check`: lint, syntax, YAML and workflow checks, every compose file rendered and validated, and a scan for committed secrets.
   - `Provenance`: every image the change pins exists, pulls, and was built by its release workflow.
   - `Integration`: the real Traefik and website roles are applied to the CI runner with fake values, the services answer through Traefik, and a second run changes nothing.

   `pr-title.yml` adds `Title and branch`. Run `just ci` locally for the first part of `Check`, and `tests/render-compose.sh` and `tests/scan-secrets.sh` for the rest.
6. The maintainer squash-merges it. The change goes out with the next release: the maintainer merges the release pull request, signs the tag and approves the deploy.

An urgent fix is an ordinary `fix/<slug>` pull request. There is no separate hotfix path.

## Rules for every change

- Nothing secret is committed, ever. Secrets are passed to the playbooks when they are applied.
- A role must be idempotent: a second run in a row reports `changed=0`.
- A role never writes into a service's data directory.
- The box is never changed by hand.

## Collaboration

Right now collaboration means opening pull requests: fork the repo, or push a `<type>/<slug>` branch if you were invited, then open a pull request. You do not need to sign commits. Only the maintainer merges and tags.

## Releases

Nobody but the maintainer releases. release-please keeps a `chore(main): release x.y.z` pull request up to date, and a draft release appears when the maintainer merges it, but it creates no tag. The maintainer signs the tag (`git tag -s x.y.z`) and pushes it, which starts the deploy. A release is published only when its deploy succeeds, so the last published release is what the box is meant to be running.

## Reporting

Use the bug template for a bug. For a security issue, follow [SECURITY.md](SECURITY.md) and do not open a public issue.

## License

By contributing you agree that your contribution is licensed under the project's license (see `LICENSE`).
