# Security

## Reporting a problem

Report it privately from this repo's **Security** tab, with **Report a vulnerability**. Please do not open a public issue or pull request for a security problem.

Include what you found, where, and how to reproduce it.

## Scope

- This repo: its Ansible roles, its workflows and its GitHub settings.
- The configuration of the services it deploys at `sushantgupta.cloud` and its subdomains.

Problems in the upstream software itself (Traefik, Seafile, MariaDB, memcached) belong with those projects.

## Secrets

Nothing secret is committed to this repo. If you find a credential in the code or its history, report it as above. It will be rotated, which is the fix. Rewriting history does not unpublish what a public repo has already served.
