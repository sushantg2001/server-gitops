# seafile

Seafile Pro file sync, with MariaDB and memcached, at `storage.sushantgupta.cloud`.

## What it does

1. Asserts the three Seafile secrets are set, except under `--check`.
2. Copies `files/docker-compose.yml`.
3. Writes `.env` from `templates/env.j2`, with mode `0600` and `no_log`. The compose file reads its `${...}` values from it.
4. Loads each image in `seafile_image_tarballs` from `seafile/images/` if it is not already present, since the compose file sets `pull_policy: never`.
5. Starts the project. Seafile waits for MariaDB's health check.

This role manages exactly two files: `docker-compose.yml` and `.env`.

## Never touches

- `data/`: Seafile's data, and the `conf/` it writes for itself.
- `mysql/`: the database.

## Snapshots

`files/snapshots/` holds copies of the config files Seafile writes inside `data/`, so a box can be rebuilt without the setup wizard. The role never pushes them. Take one after changing Seafile's settings, then commit it:

```bash
just seafile-snapshot
```

## Variables and secrets

| Name | From |
|---|---|
| `seafile_dir` | `group_vars/all/vars.yml` |
| `seafile_image_tarballs` | `defaults/main.yml`, image names and tarball files, kept in step with the compose file |
| `seafile_db_root_password` | passed in when the role is applied |
| `seafile_admin_email` | passed in when the role is applied |
| `seafile_admin_password` | passed in when the role is applied. Used only on first setup |

Changing the database root password needs a step inside MariaDB first, before the role is applied with the new value.

## Run

```bash
just seafile -e @/tmp/seafile-secrets.yml   # a vars file only you can read
just logs seafile
```
