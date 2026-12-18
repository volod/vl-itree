# Configuration

How the vl-itree stack is configured: which file holds what, where each
default lives, how the runtime env is built, and the shared script
constants.

Back to the [README](../README.md).

## Files

| Path | Tracked | Purpose |
| --- | --- | --- |
| `Makefile`, `make/*.mk`, `make/help.awk`, `make/plan-status.awk` | yes | Entry points; each stack target runs one `scripts/itree.sh` command |
| `scripts/itree.sh` | yes | Launcher: `init`, `up`, `check`, `down`, `db-up`, `ps`, `logs`, `rotate-db-password`, `export-ca`, `verify`, `version`, `prune-images` |
| `scripts/itree-backup.sh` | yes | Backup ([backup-restore.md](backup-restore.md)) |
| `scripts/lib/config.sh` | yes | **All script constants** (see [Script constants](#script-constants)) |
| `scripts/lib/common.sh` | yes | Shared helpers (parsing, layout, Docker); loads `config.sh`, `checks.sh`, `instance.sh`, `render.sh` and `ownership.sh` |
| `scripts/lib/checks.sh`, `render.sh`, `instance.sh` | yes | Validation, rendering of the runtime env, instance names |
| `scripts/lib/images.sh`, `secrets.sh` | yes | Image cache and pruning; `init` and `rotate-db-password` |
| `scripts/lib/ownership.sh` | yes | `ITREE_UID`/`ITREE_GID` and the refusal of a volume with files of another owner |
| `scripts/lib/verify.sh` | yes | `verify`: read-only checks of the API and the web UI over the site URL (loaded by `itree.sh`) |
| `docker/docker-compose.yml` | yes | Compose recipe (based on official 1.7.6, hardened); no fallback defaults |
| `docker/docker-compose.tls-owner.yml` | yes | Overlay that mounts an owner certificate read-only |
| `docker/docker-compose.db-port.yml` | yes | Overlay that publishes PostgreSQL on `127.0.0.1` |
| `docker/Caddyfile` | yes | Official 1.7.6 Caddyfile with marked local TLS and redirect changes |
| `docker/defaults.env` | yes | **Every owner setting with its default value**, and the password placeholder |
| `docker/versions.env` | yes | Pinned images (tag and digest) |
| `.env.example` | yes | The settings an owner usually changes, without repeating defaults |
| `.env` | **no** | Owner settings and secrets (mode 600). Never overwritten or deleted by the scripts, except the password line changed by `rotate-db-password`. |
| `.data/` (`ITREE_DATA_DIR`) | no | Everything the stack writes, see [Data directory](#data-directory) |
| `docs/` | yes | This documentation ([index](README.md)) |
| `AGENTS.md`, `CLAUDE.md`, `GEMINI.md` | yes | Rules for coding agents and contributors |
| `tests/` | yes | Offline tests ([testing.md](guide/testing.md)) |
| `.github/workflows/ci.yml` | yes | CI: runs `make ci` on every pull request and push to `main` ([testing.md](guide/testing.md#continuous-integration)) |

## Where a value lives

| Kind of value | File | Who changes it |
| --- | --- | --- |
| Script constants: file locations, service names, in-container paths and ports, backup contents, password policy | `scripts/lib/config.sh` | maintainer |
| Owner settings and their defaults: data directory, instance, ports, bind address, site URL, TLS mode, InvenTree settings | `docker/defaults.env` | maintainer (defaults); the owner overrides them in `.env` |
| Secrets and local overrides | `.env` | owner |
| Image tags and digests | `docker/versions.env` | maintainer, during an [upgrade](upgrade.md) |

Each default is written once, in `docker/defaults.env`. The compose files use
`${VAR:?}` only, never a `${VAR:-default}` fallback. `.env.example` names
settings without repeating their default values. The tests read their
expected values from `docker/defaults.env`. The repository tests check all of
this.

## Runtime env

The launcher builds the runtime env `ITREE_DATA_DIR/compose.env` (mode 600)
from these sources, later ones winning:

1. `docker/defaults.env`, the defaults;
2. `.env`, the owner's secrets and overrides. It is parsed as `KEY=VALUE`
   text and never run as shell code;
3. the process environment, for credential keys only (`ITREE_ENV_KEYS`):
   `INVENTREE_DB_PASSWORD`, `INVENTREE_ADMIN_USER`, `INVENTREE_ADMIN_EMAIL`,
   `INVENTREE_ADMIN_PASSWORD`;
4. `docker/versions.env`;
5. computed values: the paths `ITREE_RUNTIME_ENV_FILE` and
   `INVENTREE_EXT_VOLUME`, the TLS mode, `INVENTREE_ALLOWED_HOSTS`,
   `INVENTREE_TRUSTED_ORIGINS`, `INVENTREE_SESSION_COOKIE_SECURE`, the
   database and cache hosts and ports of the Compose services, and the
   instance names `COMPOSE_PROJECT_NAME` and `ITREE_CT_*`.

An empty value means "unset": it is left out of the runtime env, so
InvenTree never receives an empty setting. Server and worker read the
runtime env as `env_file`; the proxy and the cache receive only the
variables they need.

`.env` cannot set pinned keys (`ITREE_PINNED_KEYS`) or computed keys
(`ITREE_COMPUTED_KEYS`); such lines are ignored with a warning. A key that is
neither in `docker/defaults.env`, nor a credential key, nor an `INVENTREE_*`
setting (InvenTree reads many more) draws a warning, because it is most
likely a typo; it is still passed on.

Before calling `docker compose`, the launcher unsets every key it rendered
from the environment. A variable exported in your shell therefore cannot
override a validated value: Compose would otherwise prefer the shell value
to the one in the runtime env.

`.env` format: `KEY=VALUE`, one per line, no shell expansion. An optional
`export ` prefix and one pair of surrounding quotes are accepted. Error
messages show the file name and line number, never the line itself.

Create `.env` once with `make init`: it copies `.env.example` (mode 600) and
fills `INVENTREE_DB_PASSWORD` with a random value. It refuses to overwrite an
existing `.env`, and it refuses when the data directory already holds a
database (that database keeps its password). Password rules and rotation:
[secrets.md](secrets.md). Network and certificate settings:
[network-tls.md](network-tls.md).

## Data directory

Everything the stack writes lives under one directory, `ITREE_DATA_DIR`
(default `.data`, relative to the repository root; an absolute path puts it
elsewhere, for example on another disk):

| Path | Contents |
| --- | --- |
| `compose.env` | Runtime env (mode 600), generated on every command, removed by `down` |
| `volume/` | Persistent data, mounted as `INVENTREE_EXT_VOLUME`; `volume/pgdb/` is PostgreSQL |
| `backups/` | Backups ([backup-restore.md](backup-restore.md)) |
| `images/` | Optional image tarball cache |
| `root-ca.crt` | Default target of `make export-ca` |

`up` creates `volume/` with mode 755; the data directory itself is created
with mode 700. Everything below `volume/` belongs to the user the containers
run as ([Data ownership](#data-ownership)), so the owner can read, back up,
move and delete it without `sudo`.
`ITREE_DATA_DIR` may not be the repository root, `docker/` or `scripts/`.

Every mount is a bind mount with `create_host_path: false`, and no named
volume exists, so no Docker command removes the data: `make down` removes
containers, the network and anonymous volumes only. When the data directory
is missing, for example because its disk is not mounted yet when Docker starts
the containers at boot (`restart: unless-stopped`), the containers fail to
start instead of creating an empty instance in the empty mount point.

The scripts refuse to run while vl-itree 1.x runtime files are in the
repository root (`.env.local`, `inventree-volume/`, `inventree-dump/`,
`docker-images/`, or a `.env` generated by 1.x), so a 2.x start never creates
an empty instance beside the old data. See
[From 1.x to 2.0](upgrade.md#from-1x-to-20).

## Data ownership

Every container runs as `ITREE_UID:ITREE_GID`. Both are empty in
`docker/defaults.env`, which means the user who runs `make` (`id -u`,
`id -g`); the launcher writes the resolved ids to the runtime env. Set both in
`.env` to run the stack for a service account while `make` runs as another
user, for example from a root-run systemd unit. Root (`0`) and non-numeric
values are refused. `make` creates missing directories of the volume as the
user who runs it, so the volume must already belong to the account: run the
first `make up` as the account itself, or give it a volume it owns with all
of `ITREE_VOLUME_DIRS`. Otherwise the start is refused like any data of
another owner (below).

- PostgreSQL, Redis and Caddy run as that user directly (`user:` in
  `docker-compose.yml`). The official images support an arbitrary user when
  their data directory belongs to it. Caddy can still listen on ports below
  1024 (for example `INVENTREE_HTTPS_PORT=443`): Docker lets every process of
  a container bind them (`net.ipv4.ip_unprivileged_port_start=0`; checked with
  880 and 844 in [record 0009](impl/records/0009-upgrade-path-pre-release-audit-v2-1-0.md)).
- The InvenTree image keeps its Python packages in `/root/.local` behind a
  0700 `/root`, so server and worker cannot start as another user. They start
  as root, open `/root` for traversal in the container's own layer (the image
  is not changed), and drop to `ITREE_UID:ITREE_GID` with `setpriv` before
  `init.sh` runs. They get `HOME=/tmp` and `PYTHONUSERBASE=/root/.local`.
  Because the entrypoint is replaced, the compose file repeats the image's
  command; compare it with `docker image inspect` after a pin change.
- `up` collects the static files as the same user (`docker compose exec
  --user`).
- Every container runs with `no-new-privileges` (`security_opt` in
  `docker-compose.yml`): no process gains a privilege after the container
  starts. The InvenTree and PostgreSQL images ship setuid-root programs
  (`su`, `mount`, `passwd`, ...); started by the container user, also from
  `docker exec -u`, they run as that user without capabilities instead of
  as root, and file capabilities grant nothing either. The drop from root in
  server and worker still works, and a `docker exec` without `-u` into them
  is still root. Measured in [record 0010](impl/records/0010-validated-configuration-no-new-privileges.md).
- Installing InvenTree plugins with pip (`plugins.txt`) needs a writable
  package location: set `INVENTREE_PY_ENV=/home/inventree/data/env` in
  `.env`, and `init.sh` creates a virtual environment in the volume.

`up`, `db-up`, a backup that has to start the database, and
`rotate-db-password` refuse to start containers while the volume holds files
of another owner (data written by vl-itree 2.0.x, which ran containers as
root and as the image users of PostgreSQL and Redis). Nothing is changed;
the message names examples and both fixes:

```bash
# Keep the data
make down && sudo chown -R "$(id -u):$(id -g)" .data/volume
```
```bash
# Or start fresh: deletes the database, the secret key and the CA
make down && sudo rm -rf .data/volume
```
Without `sudo`, run the same `chown` in a container
([From 2.0.0 to 2.1.0](upgrade.md#from-200-to-210)).

Manual commands in the server or worker run as root unless `-u` says
otherwise, because those containers start as root (see above). A root command
that writes files, for example `invoke static`, leaves root-owned files that
the next `make up` refuses. Run them as the data owner:

```bash
docker exec -u "$(id -u):$(id -g)" <instance>-server invoke static --clear
```

### Rootless Docker and userns-remap

vl-itree needs a rootful Docker daemon without `userns-remap`, where
container id N is host id N. `check`, `up`, `db-up`, `rotate-db-password`
and a backup that has to start the database read the daemon's security
options (`docker info`) and refuse `name=rootless` and `name=userns` before
anything is created, pulled or started. They follow `DOCKER_HOST` and the
current Docker context, like every other command. If `docker info` cannot be
read, the check is skipped and the start reports its own error.

Why no choice of ids works there (measured, record
[0006](impl/records/0006-stack-lifecycle-rootless-docker-ownership.md)):

- **Rootless Docker** maps only container root to the user; container id
  1000 becomes a subordinate id such as 100999. PostgreSQL refuses to run as
  root ("root" execution of the PostgreSQL server is not permitted), and the
  image's entry point drops to its own user, so the database directory would
  always belong to a subordinate id.
- **userns-remap** maps every container id, root included, to a subordinate
  id (for example 0 to 165536, 1000 to 166536), so no container can write
  files of the user. Docker can opt a container out (`userns_mode: host`),
  but that would undo the isolation the daemon was configured for, so
  vl-itree does not.

Without the refusal, the database container cannot create `pgdb` in the
volume and `up` fails after the health timeout with only "container is
unhealthy".

## Instances

One host can run more than one stack. Each stack needs its own checkout (or
a copy of the tracked files) with its own `.env` and data directory. Two
settings in `.env` keep the stacks apart:

- `ITREE_INSTANCE` names the instance. Empty (the default instance) keeps the
  Compose project `docker` and the containers `inventree-db`,
  `inventree-cache`, `inventree-server`, `inventree-worker` and
  `inventree-proxy`. A name such as `kn-test` makes the project `kn-test` and
  the containers `kn-test-db`, ..., `kn-test-proxy`. Lowercase letters, digits
  and `-`, starting with a letter, at most 31 characters, and not `docker` or
  `inventree`. Service names stay the same, so the stack's internal host names
  (`inventree-db`, `inventree-server`, ...) do not change.
- Each instance needs its own `INVENTREE_HTTP_PORT`, `INVENTREE_HTTPS_PORT`
  and site URL, and its own `INVENTREE_DB_HOST_PORT` when that is set.

For example, a test stack beside the default instance:
```
ITREE_INSTANCE=kn-test
INVENTREE_HTTP_PORT=28080
INVENTREE_HTTPS_PORT=28443
INVENTREE_SITE_URL=https://localhost:28443
INVENTREE_DB_HOST_PORT=25433
```
Every target acts only on the instance of its checkout. Changing
`ITREE_INSTANCE` of a running stack orphans its containers: run `make down`
first.

## Commands

See the [README](../README.md#commands) or `make help`. Details:

- `up` creates the data directories (`ITREE_VOLUME_DIRS`) under the volume.
  It loads pinned images from the image cache if they are there, otherwise it
  pulls them by digest and caches them. Then it starts the stack and waits
  until every container is healthy (`docker compose up --wait`). After that
  it collects the static files of the web UI in the server container
  (`invoke static --clear`) into `volume/static/`, which the proxy serves:
  the image does not collect them on start, and `INVENTREE_AUTO_UPDATE` only
  runs migrations. `--clear` removes the files of an earlier image first. If
  either step fails, `up` exits non-zero and names the step; the collection
  output is shown only on failure (its last `ITREE_STATIC_LOG_TAIL` lines).
  Running `up` again is safe and repairs an empty static directory.
- `verify` checks a running instance over its site URL, read-only and
  without a login. It needs `curl` on the host and makes no docker call.
  1. `GET /api/` must answer 200 with InvenTree's JSON; the version must
     equal the pinned `INVENTREE_TAG` (another version means a container of
     an earlier pin is running). It reports the version and the API version,
     and warns when the API reports no running background worker.
  2. `GET /web/` must name the web UI bundle (`index-*.js`), and that asset
     must answer 200 with a body. The page names the bundle even when the
     static files are missing, so this is the check that catches INVE-E1.

  curl connects to the published port of this host (the bind address;
  `0.0.0.0` means `127.0.0.1`) and sends the site host name, so DNS is not
  checked. The certificate is verified against `CA_FILE` when given
  (`make verify CA_FILE=path`), else the exported internal CA
  (`ITREE_DATA_DIR/root-ca.crt`, from `make export-ca`) in TLS mode
  `internal`, or the system trust store in mode `owner`. A refused
  connection, a timeout or a failed TLS check stops at once and says what to
  check; the HTTP checks all run and each failure is named. Exit 0 when all
  pass, 1 otherwise. `make verify-dev` checks what `up-dev` serves
  ([development mode](guide/development.md#development-mode)).
- `down` removes the containers, the network and their anonymous volumes
  (`--volumes`; every service keeps its data in bind mounts under the data
  directory, which stays untouched), and the runtime env.
- `prune-images` removes cached tarballs that match no current pin, and
  `inventree/inventree` images other than the pinned one that no container
  uses. It leaves the PostgreSQL, Redis and Caddy images alone, because other
  projects on the host may use the same tags.
- `scripts/itree.sh` without a command prints its help. Unknown commands are
  rejected; they never fall through to `up`.

See [Development mode](guide/development.md#development-mode) for `up-dev` and
`check-dev`.

## Script constants

Every fixed value the scripts use is assigned in `scripts/lib/config.sh`, and
only there. `scripts/lib/common.sh` loads it, so both scripts get it through
that file; the tests load `common.sh` too. The file only assigns variables.
It needs `project_root` (the repository path) to be set first. A test fails
if a container name, in-container path or runtime file name appears as a
literal in the other scripts.

Values marked **sync** are also written literally in
`docker/docker-compose*.yml` or `docker/Caddyfile`; change both together.

| Group | Constants | Notes |
| --- | --- | --- |
| Requirements | `ITREE_MIN_COMPOSE_VERSION` | Oldest Compose with health-gated `depends_on` and `--wait` |
| Tracked files | `ITREE_DOCKER_DIR`, `ITREE_COMPOSE_FILE`, `ITREE_COMPOSE_TLS_OWNER_FILE`, `ITREE_COMPOSE_DB_PORT_FILE`, `ITREE_DEFAULTS_FILE`, `ITREE_VERSIONS_FILE`, `ITREE_CADDYFILE`, `ITREE_EXAMPLE_FILE` | Paths under the repository |
| Vendored Caddyfile | `ITREE_CADDYFILE_UPSTREAM_TAG`, `ITREE_CADDYFILE_UPSTREAM_SHA256` | Upstream tag and hash checked by the tests; update both when re-vendoring |
| Owner settings | `ITREE_SETTINGS_FILE`, `ITREE_SETTINGS_PENDING_FILE` | `.env`, `.env.pending` |
| Data directory | `ITREE_RUNTIME_ENV_NAME`, `ITREE_VOLUME_NAME`, `ITREE_PGDATA_NAME` (**sync**: `PGDATA`), `ITREE_VOLUME_DIRS` (**sync**: volume mounts), `ITREE_VOLUME_MODE`, `ITREE_BACKUP_NAME`, `ITREE_IMAGES_NAME`, `ITREE_CA_EXPORT_NAME` | Entries under `ITREE_DATA_DIR`; the launcher turns them into `ITREE_RUNTIME_ENV_FILE`, `ITREE_VOLUME_ROOT`, `ITREE_PGDATA_DIR`, `ITREE_BACKUP_ROOT`, `ITREE_IMAGES_CACHE_DIR`, `ITREE_CA_EXPORT_FILE` |
| 1.x layout | `ITREE_LEGACY_SETTINGS_FILE`, `ITREE_LEGACY_PATHS`, `ITREE_LEGACY_ENV_HEADER` | Files that make the scripts refuse to run |
| Services | `ITREE_SVC_DB`, `ITREE_SVC_CACHE`, `ITREE_SVC_SERVER`, `ITREE_SVC_WORKER`, `ITREE_SVC_PROXY` (**sync**: service keys) | `inventree-db`, ...; used by `docker compose` commands and as host names |
| Container ports | `ITREE_DB_CONTAINER_PORT`, `ITREE_CACHE_CONTAINER_PORT` | Fixed by the images; rendered as `INVENTREE_DB_PORT` and `INVENTREE_CACHE_PORT` |
| Data ownership | `ITREE_OWNER_SAMPLE` | Paths of foreign-owned data named when a start is refused ([Data ownership](#data-ownership)) |
| Static files | `ITREE_STATIC_LOG_TAIL` | Lines of `invoke static` output that `up` prints when the collection fails |
| Verify | `ITREE_VERIFY_TIMEOUT`, `ITREE_VERIFY_API_PATH`, `ITREE_VERIFY_WEB_PATH`, `ITREE_VERIFY_ASSET_PATTERN` | Seconds per request, the requested paths and the pattern of the web UI bundle ([Commands](#commands)) |
| Instances | `ITREE_DEFAULT_PROJECT`, `ITREE_DEFAULT_CONTAINER_PREFIX`, `ITREE_INSTANCE_PATTERN` | See [Instances](#instances) |
| Containers | `ITREE_CT_DB`, `ITREE_CT_CACHE`, `ITREE_CT_SERVER`, `ITREE_CT_WORKER`, `ITREE_CT_PROXY` | Default-instance names; the launcher sets them per instance and writes them to the runtime env for `container_name` |
| In-container paths | `ITREE_DB_DATA_DIR` (**sync**: database volume mount), `ITREE_PROXY_CA_ROOT` | Data volume in the database container; Caddy's internal CA root |
| Images | `ITREE_IMAGE_TABLE` (**sync**: `image:` lines), `ITREE_LEGACY_INVENTREE_IMAGE`, `ITREE_IMAGE_VERSION_LABEL` | Prefix-to-repository table; tags and digests are in `docker/versions.env` |
| Configuration keys | `ITREE_ENV_KEYS`, `ITREE_PINNED_KEYS`, `ITREE_COMPUTED_KEYS`, `ITREE_PASSTHROUGH_PREFIX` | See [Runtime env](#runtime-env) |
| Network | `ITREE_LOOPBACK_ADDR` (**sync**: HTTP and database port bindings) | Forced `--dev` bind address; health-check host |
| Password policy | `ITREE_MIN_SECRET_LENGTH`, `ITREE_PLACEHOLDER`, `ITREE_KNOWN_DEFAULTS`, `ITREE_GENERATED_PASSWORD_BYTES` | See [secrets.md](secrets.md) |
| Backups | `ITREE_DUMP_TIMESTAMP_FORMAT`, `ITREE_DUMP_DB_FILE`, `ITREE_DUMP_KEYS_FILE`, `ITREE_DUMP_ASSETS_FILE`, `ITREE_DUMP_METADATA_FILE`, `ITREE_DUMP_CHECKSUM_FILE`, `ITREE_BACKUP_REQUIRED_KEYS`, `ITREE_BACKUP_OPTIONAL_KEYS`, `ITREE_BACKUP_ASSET_DIRS`, `ITREE_BACKUP_STOP_QUIESCED`, `ITREE_BACKUP_STOP_OFFLINE` | See [backup-restore.md](backup-restore.md) |

To change a constant: edit `scripts/lib/config.sh`, update any **sync**
location, then run `make ci` ([testing.md](guide/testing.md)).

## Troubleshooting

- **"the data volume holds files that do not belong to ...".** The volume
  has files of another user, usually from vl-itree 2.0.x or from a restore
  run with `sudo`. Change their owner or start fresh, as the message says
  ([Data ownership](#data-ownership)).
- **"the Docker daemon runs rootless" or "runs with userns-remap".** Use the
  system's rootful Docker daemon with your user in the `docker` group: unset
  `DOCKER_HOST` or run `docker context use default`, or remove
  `userns-remap` from the daemon's `daemon.json`
  ([Rootless Docker and userns-remap](#rootless-docker-and-userns-remap)).
- **Server or worker restarts with "Permission denied".** A pin change may
  have moved the image's packages or changed its command; compare
  `docker image inspect -f '{{.Config.Cmd}}'` of the new image with the
  server `command:` in `docker-compose.yml`.
- **A setting from your shell has no effect.** Only the credential keys are
  read from the environment (see [Runtime env](#runtime-env)); put other
  settings in `.env`.
- **"the repository root holds vl-itree 1.x runtime files".** Move them as
  described in [From 1.x to 2.0](upgrade.md#from-1x-to-20).
