# pull_images

Pulls a service's images from GHCR, by digest, when the box does not have them yet. The service roles use it, and it is never run on its own.

| Variable | Use |
|---|---|
| `pull_images_refs` | the images to pull, each `name@sha256:...` |
| `ghcr_token` | a token that can read the packages. CI passes its job's own. By hand, pass one of yours with `read:packages` in the secrets file |
| `ghcr_username` | optional, any name works with a token |

The login is removed after the pull, so the box keeps no token.
