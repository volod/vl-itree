# Pinned images

Back to the [README](../README.md).

All images are pinned by tag and digest in `docker/versions.env`, the single
source of truth. The launcher copies them into the runtime env. `.env`
cannot override them. Keep this table in sync when upgrading.
See the [upgrade procedure](upgrade.md#upgrade-procedure).

| Service | Image | Tag | Digest |
| --- | --- | --- | --- |
| server, worker | `inventree/inventree` | `1.7.6` | `sha256:f41bf1b301a50533a07a9d83450284b19cdde0a3e586e5f8048d0122e5d7521a` |
| database | `postgres` | `17.12` | `sha256:b60e90042aa6b8dbecd58e224b3e36114dbf8ad754465264c2476ad58a86e45c` |
| cache | `redis` | `7.4.12-alpine` | `sha256:7f7d30b7fdd09467bac58198a1f166dd69789d348d4fe859cccb20e0cf287fbe` |
| proxy | `caddy` | `2.11.9-alpine` | `sha256:003a97808e781aa9f7e75cc2f43d34d461099031faf5e20faefb9f61126836f0` |

The multi-arch index digests were checked against Docker Hub and
`registry-1.docker.io` on 2026-12-16 for InvenTree and on 2026-11-21 for the
other images. When the pin was set, `inventree/inventree:1.7.6` had the same
digest as `stable`, `postgres:17.12` matched `postgres:17`, and
the other two matched the official recipe's `redis:7-alpine` and
`caddy:alpine`. Show the pins and the deployed version with
`make version`. `make prune-images` removes InvenTree images of earlier pins
that no container uses.
