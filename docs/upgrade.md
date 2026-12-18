# Upgrade

How to update from vl-itree 2.0.0 to 2.1.0, how to move a vl-itree 1.x
checkout to the 2.x layout, how to change the
pinned InvenTree version safely, the PostgreSQL major version policy, the
InvenTree release-note items from 1.0.7 to 1.7.6, and the one-time migration
of an instance from the scripts before vl-itree.

Back to the [README](../README.md).

## From 2.0.0 to 2.1.0

InvenTree, the images and the data format stay the same. Two things change
([2.1.0 release notes](release-notes/v2.1.0.md)):

- `make up` collects the static files, so a web UI that showed INVE-E1 loads.
- Containers run as the user who runs `make` (`ITREE_UID`, `ITREE_GID`), so
  the data volume must belong to that user. A volume written by 2.0.0 holds
  files of root and of the image users of PostgreSQL and Redis; `make up`
  refuses it and changes nothing.

With the 2.0.0 checkout, stop the stack, update the checkout (`git pull`, or
check out the `v2.1.0` tag), then run one of the two:

```bash
# Keep the data
make down && sudo chown -R "$(id -u):$(id -g)" .data/volume && make up
```
```bash
# Or start fresh: deletes the database, the secret key and the CA
make down && sudo rm -rf .data/volume && make up
```
Without `sudo`, keep the data with the same `chown` in a container of the
pinned Redis image, which is already on the host (run it in the checkout):

```bash
make down && docker run --rm --network none --user 0:0 --entrypoint chown \
  -v "$PWD/.data/volume:/v" "redis@$(sed -n 's/^REDIS_DIGEST=//p' docker/versions.env)" \
  -R "$(id -u):$(id -g)" /v && make up
```
Then run `make verify` (with the CA exported earlier, or `make export-ca`
first). Keeping the data needs no backup step: only the owner of the files changes;
the database, the secret key, the CA and the API tokens stay as they are. Use
your `ITREE_DATA_DIR` if you moved it. From now on run manual commands in the
server or worker as that user (`docker exec -u "$(id -u):$(id -g)" ...`; see
[Data ownership](configuration.md#data-ownership)).

This upgrade was run end to end on a throwaway 2.0.0 instance with data and an
API token in [record 0009](impl/records/0009-upgrade-path-pre-release-audit-v2-1-0.md):
`make up` refused the old volume and changed nothing; after the `chown` it
started in about 40 seconds, `make verify` passed with the CA exported under
2.0.0, the old token and the data were still there, and nothing under the
volume belonged to another user.

## From 1.x to 2.0

vl-itree 2.0 keeps the containers, the Compose project, the images and the
data format of 1.x. Only the repository layout changes: owner settings move
from `.env.local` to `.env`, and everything the stack writes moves under the
data directory `.data/` ([configuration.md](configuration.md#data-directory)).
The 2.x scripts refuse to run while a 1.x file is still in the repository
root. Move them once, in this order:

```bash
# 1. With the 1.x checkout: stop the stack (removes the generated .env)
bash run-itree.sh down

# 2. Update the checkout to 2.x (git pull, or check out the latest v2.x tag)

# 3. Move the owner settings and the runtime data
mv .env.local .env
mkdir -m 700 .data
mv inventree-volume .data/volume
[ ! -d inventree-dump ] || mv inventree-dump .data/backups
[ ! -d docker-images ] || mv docker-images .data/images
[ ! -f inventree-root-ca.crt ] || mv inventree-root-ca.crt .data/root-ca.crt

# 4. Validate and start
make check
make up
```
`mv` within one file system only renames, so the PostgreSQL files keep their
owner. To put the data on another disk, set `ITREE_DATA_DIR` in `.env` and
move the directories there with `sudo mv` (data from 1.x belongs to root
and the container users; see [Data ownership](configuration.md#data-ownership)
for what 2.1 expects). Because the containers, the network and the
internal CA are the same, clients keep working: same URL, same CA, same API
tokens. A named instance (`ITREE_INSTANCE`) is moved the same way in its own
checkout.

Command changes: `make <target>` replaces `bash run-itree.sh <command>`
(`up`, `check`, `down`, `version`, `export-ca`, `rotate-db-password`), and
`make backup`, `make backup-offline` and `make backup-before-upgrade` replace
`bash run-itree-dump.sh [--offline] [--no-restart]`. The scripts themselves
are `scripts/itree.sh` and `scripts/itree-backup.sh`. See the
[2.0.0 release notes](release-notes/v2.0.0.md).

## Upgrade procedure

`INVENTREE_AUTO_UPDATE=True` stays enabled, so migrations run on the first
start after the pinned image changes. Change the pin **only after a fresh
offline backup**:

1. `make backup-before-upgrade`, then copy the backup off the machine
   ([backup-restore.md](backup-restore.md)).
2. Change `INVENTREE_TAG` and `INVENTREE_DIGEST` in `docker/versions.env`,
   and the [Pinned images](pinned-images.md) table.
   Take the tag from the `inventree/InvenTree` GitHub release (not a
   pre-release), and the digest from Docker Hub for that exact tag. Never use
   `stable` or `latest`. Read the release notes between the two versions,
   and compare `contrib/container/docker-compose.yml` and `Caddyfile` at the
   new tag with `docker/`. If you re-vendor the Caddyfile, update
   `ITREE_CADDYFILE_UPSTREAM_TAG` and `ITREE_CADDYFILE_UPSTREAM_SHA256` in
   `scripts/lib/config.sh`. Run `make ci`.
3. `make up`, and let migrations run: `make logs SERVICE=inventree-server`.
   A large jump can take minutes. `up` waits until every container is
   healthy and then collects the static files of the new image (removing
   those of the old one). If `up` reports the server unhealthy while
   migrations are still running, wait for them to finish and run `make up`
   again.
4. Confirm the version and the web UI over the site URL: `make verify`
   ([Commands](configuration.md#commands)). It passes only when `GET /api/`
   reports the pinned version (for 1.7.6: API version 570) and the web UI
   bundle loads. Then log in through the web UI and check the owner's usual
   workflows.
5. Keep the backup until the owner's checks pass. To roll back, restore that
   backup with the previous pin. After the checks pass, `make prune-images`
   removes the image of the previous pin.

## PostgreSQL major upgrade

The PostgreSQL major version stays at 17; the official 1.7.6 recipe also
uses 17. A future major change (for example to 18) cannot reuse the data
directory. It needs a dump with the old major, a fresh data directory with
the new major, and a restore
([backup-restore.md](backup-restore.md#restore), steps 2 to 5). Treat it as
its own change; never bump the major together with an InvenTree upgrade.

## Release notes from 1.0.7 to 1.7.6: manual steps

The deployed version could not be read on the build host (no container or
cached image there). The previous `docker-compose.yml` is identical to the
official recipe of 1.0.7 to 1.1.12, so the deployed image is at least about
1.0.7. Run `make version` with the old stack running to confirm.
Items that need action or attention:

- **1.2.0**: PostgreSQL 14 or newer is required. This deployment already uses
  `postgres:17`; no action.
- **1.5.0**: API throttling is on by default (anonymous 20/minute,
  authenticated 60/second). Clients that sync in bulk must handle HTTP 429
  (`Retry-After`), or the owner tunes `INVENTREE_THROTTLE_USER` /
  `INVENTREE_THROTTLE_ANON`.
- **1.5.0**: `invoke migrate` / `invoke update` no longer create migration
  files. This matters only for custom plugins with model changes.
- **1.6.0**: API tokens use the v2 format, stored as an HMAC peppered with the
  secret key. Existing v1 tokens keep working. `GET /api/user/me/token/`
  issues a new token on every call and revokes the previous token with the
  same name. Back up `secret_key.txt` (done by the dump).
- **1.6.0**: The OAuth2/OIDC provider is on by default. It creates `oidc.pem`
  and a default public client (PKCE) at startup. Review it under Admin Center
  > identity federation.
- **1.7.0**: New `pricing` role. A migration grants it to every group that has
  `part` permissions; review groups that should not see prices.
- **1.7.1**: Token issuance endpoints enforce MFA rules. While MFA is
  enforced site-wide, tokens of users without MFA are refused.
- **API breaking changes** in 1.1.0, 1.2.0, 1.3.0, 1.4.0, 1.5.0, 1.6.0 and
  1.7.0: generic status, parameters, tags filters, unified metadata
  endpoints, supplier parts, removal of image download, barcode scan API,
  duplication API, optional field permissions, FSM states, renamed filters,
  notes. Review existing API integrations against the 1.7.6 API schema
  before relying on them.
- **1.7.4 to 1.7.6**: bug-fix releases with no manual steps. They add no
  database migration, keep API version 570, and leave the compose recipe,
  `.env` template, Caddyfile and Django settings unchanged. 1.7.4 lets a user
  with only the `view` role read model metadata (KN binding reads). 1.7.5 fixes
  the URL in magic-link emails (security patch). 1.7.6 adds permission checks
  for custom exporters.
- **Plugins**: if `INVENTREE_PLUGINS_ENABLED=True` loads custom plugins
  (`plugins.txt`, `plugins/`), check that they support 1.7.x (plugin tables
  moved in 1.3.0; frontend plugin library updated in 1.7.0).
- **Compose recipe** (adopted here): healthchecks with health-gated
  `depends_on` (1.5.3), a Redis `/data` volume with persistence disabled
  (1.2.0/1.5.0), `INVENTREE_WEB_PORT` and `INVENTREE_SERVER` (1.3.0),
  and the X-Forwarded settings.

## One-time migration of the existing instance

This applies to an instance run by the scripts before vl-itree, which served
plain HTTP on all interfaces (`0.0.0.0:8080`) with the database password
`inventree`, and kept its data in `inventree-volume/` of the checkout. First
move that directory to `.data/volume` (`mkdir -m 700 .data && mv
inventree-volume .data/volume`) and remove the generated `.env`, then:

1. With the old stack still running: `make version`, and record the deployed
   version.
2. `make backup-before-upgrade`. It works against the old containers and
   leaves them stopped. Copy the backup off the machine.
3. `cp .env.example .env && chmod 600 .env` (not `make init`: the existing
   database keeps its password). Set the network and TLS settings
   ([network-tls.md](network-tls.md)), and leave `INVENTREE_DB_PASSWORD` as
   the placeholder.
4. `make rotate-db-password`. It sets a strong password in the database and
   in `.env` ([secrets.md](secrets.md#database-password-rotation)).
5. `make up`. This deploys 1.7.6 and runs migrations. Then follow
   [Upgrade procedure](#upgrade-procedure), steps 4 and 5.
6. In `internal` mode: `make export-ca`, and distribute the root
   ([network-tls.md](network-tls.md#client-trust)).
7. Create the KN user ([kn-api-user.md](kn-api-user.md)).

`config/Caddyfile` in the volume, which the old scripts copied, is no longer
used; the backup keeps it in `assets.tar.gz`. Caddy keeps its state in
`.data/volume/caddy/{data,config,log}`.
