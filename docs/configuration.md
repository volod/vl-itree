# Configuration

How the vl-itree stack is configured: which file holds what, where each
default lives, how the runtime env is built, and the shared script
constants.

Back to the [README](../README.md).

## Files

| Path | Tracked | Purpose |
| --- | --- | --- |
| `Makefile`, `make/*.mk`, `make/help.awk` | yes | Entry points; each stack target runs one `scripts/itree.sh` command |
| `scripts/itree.sh` | yes | Launcher: `init`, `up`, `check`, `down`, `db-up`, `ps`, `logs`, `rotate-db-password`, `export-ca`, `version`, `prune-images` |
| `scripts/itree-backup.sh` | yes | Backup ([backup-restore.md](backup-restore.md)) |
| `scripts/lib/config.sh` | yes | **All script constants** (see [Script constants](#script-constants)) |
| `scripts/lib/common.sh` | yes | Shared helpers (parsing, layout, Docker); loads `config.sh`, `checks.sh`, `instance.sh` and `render.sh` |
| `scripts/lib/checks.sh`, `render.sh`, `instance.sh` | yes | Validation, rendering of the runtime env, instance names |
| `scripts/lib/images.sh`, `secrets.sh` | yes | Image cache and pruning; `init` and `rotate-db-password` |
| `docker/docker-compose.yml` | yes | Compose recipe (based on official 1.7.6, hardened); no fallback defaults |
| `docker/docker-compose.tls-owner.yml` | yes | Overlay that mounts an owner certificate read-only |
| `docker/docker-compose.db-port.yml` | yes | Overlay that publishes PostgreSQL on `127.0.0.1` |
| `docker/Caddyfile` | yes | Official 1.7.6 Caddyfile with marked local TLS and redirect changes |
| `docker/defaults.env` | yes | **Every owner setting with its default value**, and the password placeholder |
| `docker/versions.env` | yes | Pinned images (tag and digest) |
| `.env.example` | yes | The settings an owner usually changes, without repeating defaults |
| `.env` | **no** | Owner settings and secrets (mode 600). Never overwritten or deleted by the scripts, except the password line changed by `rotate-db-password`. |
| `.data/` (`ITREE_DATA_DIR`) | no | Everything the stack writes, see [Data directory](#data-directory) |
| `docs/` | yes | This documentation |
| `tests/` | yes | Offline tests ([testing.md](testing.md)) |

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

`up` creates `volume/` with mode 755, because PostgreSQL runs as another user
inside its container. The data directory itself is created with mode 700.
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
  pulls them by digest and caches them. Then it starts the stack.
- `down` removes the containers, the network and their anonymous volumes
  (`--volumes`; every service keeps its data in bind mounts under the data
  directory, which stays untouched), and the runtime env.
- `prune-images` removes cached tarballs that match no current pin, and
  `inventree/inventree` images other than the pinned one that no container
  uses. It leaves the PostgreSQL, Redis and Caddy images alone, because other
  projects on the host may use the same tags.
- `scripts/itree.sh` without a command prints its help. Unknown commands are
  rejected; they never fall through to `up`.

See [Development mode](development.md#development-mode) for `up-dev` and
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
| Instances | `ITREE_DEFAULT_PROJECT`, `ITREE_DEFAULT_CONTAINER_PREFIX`, `ITREE_INSTANCE_PATTERN` | See [Instances](#instances) |
| Containers | `ITREE_CT_DB`, `ITREE_CT_CACHE`, `ITREE_CT_SERVER`, `ITREE_CT_WORKER`, `ITREE_CT_PROXY` | Default-instance names; the launcher sets them per instance and writes them to the runtime env for `container_name` |
| In-container paths | `ITREE_DB_DATA_DIR` (**sync**: database volume mount), `ITREE_PROXY_CA_ROOT` | Data volume in the database container; Caddy's internal CA root |
| Images | `ITREE_IMAGE_TABLE` (**sync**: `image:` lines), `ITREE_LEGACY_INVENTREE_IMAGE`, `ITREE_IMAGE_VERSION_LABEL` | Prefix-to-repository table; tags and digests are in `docker/versions.env` |
| Configuration keys | `ITREE_ENV_KEYS`, `ITREE_PINNED_KEYS`, `ITREE_COMPUTED_KEYS`, `ITREE_PASSTHROUGH_PREFIX` | See [Runtime env](#runtime-env) |
| Network | `ITREE_LOOPBACK_ADDR` (**sync**: HTTP and database port bindings) | Forced `--dev` bind address; health-check host |
| Password policy | `ITREE_MIN_SECRET_LENGTH`, `ITREE_PLACEHOLDER`, `ITREE_KNOWN_DEFAULTS`, `ITREE_GENERATED_PASSWORD_BYTES` | See [secrets.md](secrets.md) |
| Backups | `ITREE_DUMP_TIMESTAMP_FORMAT`, `ITREE_DUMP_DB_FILE`, `ITREE_DUMP_KEYS_FILE`, `ITREE_DUMP_ASSETS_FILE`, `ITREE_DUMP_METADATA_FILE`, `ITREE_DUMP_CHECKSUM_FILE`, `ITREE_BACKUP_REQUIRED_KEYS`, `ITREE_BACKUP_OPTIONAL_KEYS`, `ITREE_BACKUP_ASSET_DIRS`, `ITREE_BACKUP_STOP_QUIESCED`, `ITREE_BACKUP_STOP_OFFLINE` | See [backup-restore.md](backup-restore.md) |

To change a constant: edit `scripts/lib/config.sh`, update any **sync**
location, then run `make ci` ([testing.md](testing.md)).

## Troubleshooting

- **The database never becomes healthy on a fresh install.** `up` creates
  `volume/` with mode 755. If the volume was created by hand with a
  restrictive umask such as `077`, PostgreSQL inside its container (a
  different user) cannot reach `pgdb/`; run `chmod 755 .data/volume` once.
- **A setting from your shell has no effect.** Only the credential keys are
  read from the environment (see [Runtime env](#runtime-env)); put other
  settings in `.env`.
- **"the repository root holds vl-itree 1.x runtime files".** Move them as
  described in [From 1.x to 2.0](upgrade.md#from-1x-to-20).
