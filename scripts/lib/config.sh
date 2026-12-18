# shellcheck shell=bash
# shellcheck disable=SC2034  # constants are used by the scripts that source this file
#
# vl-itree script constants: the single place for every fixed path, name, list
# and limit used by scripts/ and tests/.
#
# Sourced by scripts/lib/common.sh (and directly by the tests). The caller must
# set "project_root" (absolute path of the repository) first. This file only
# assigns variables; it defines no functions and runs no commands.
#
# What lives where:
#   scripts/lib/config.sh  (this file) fixed constants: file locations,
#                          service names, in-container paths, backup contents,
#                          password policy. Change them here only.
#   docker/defaults.env    every owner setting with its default value: data
#                          directory, instance, ports, bind address, site URL,
#                          TLS mode, InvenTree settings. The owner overrides
#                          them in .env.
#   docker/versions.env    pinned image tags and digests.
#
# Values marked "keep in sync" are also written literally in
# docker/docker-compose*.yml or docker/Caddyfile; change both together.
# Reference: docs/configuration.md, section "Script constants".

: "${project_root:?set project_root before sourcing scripts/lib/config.sh}"

# ---------------------------------------------------------------------------
# Requirements
# ---------------------------------------------------------------------------

# Oldest Docker Compose that supports healthcheck-gated depends_on and --wait.
ITREE_MIN_COMPOSE_VERSION="2.20.0"

# ---------------------------------------------------------------------------
# Repository files (tracked)
# ---------------------------------------------------------------------------

ITREE_DOCKER_DIR="$project_root/docker"
ITREE_COMPOSE_FILE="$ITREE_DOCKER_DIR/docker-compose.yml"
# Overlay added when INVENTREE_TLS_MODE=owner.
ITREE_COMPOSE_TLS_OWNER_FILE="$ITREE_DOCKER_DIR/docker-compose.tls-owner.yml"
# Overlay added when INVENTREE_DB_HOST_PORT is set: PostgreSQL on loopback.
ITREE_COMPOSE_DB_PORT_FILE="$ITREE_DOCKER_DIR/docker-compose.db-port.yml"
# Every owner setting and its default; the only place defaults are written.
ITREE_DEFAULTS_FILE="$ITREE_DOCKER_DIR/defaults.env"
ITREE_VERSIONS_FILE="$ITREE_DOCKER_DIR/versions.env"
ITREE_CADDYFILE="$ITREE_DOCKER_DIR/Caddyfile"
ITREE_EXAMPLE_FILE="$project_root/.env.example"

# Upstream source of docker/Caddyfile. Removing the "vl-itree: begin/end"
# blocks from docker/Caddyfile must give a file with this sha256.
ITREE_CADDYFILE_UPSTREAM_TAG="1.7.6"
ITREE_CADDYFILE_UPSTREAM_SHA256="df6ca810f79b328ad47f451035450fbac261e5b0298c7e1b06b2027f316b2544"

# ---------------------------------------------------------------------------
# Owner settings (untracked, see .gitignore)
# ---------------------------------------------------------------------------

# Owner settings and secrets. Never deleted; only rotate-db-password
# rewrites its INVENTREE_DB_PASSWORD line.
ITREE_SETTINGS_FILE="$project_root/.env"
# Written before ALTER ROLE and moved over ITREE_SETTINGS_FILE after it
# succeeds. It stays next to .env, so the move is atomic.
ITREE_SETTINGS_PENDING_FILE="$ITREE_SETTINGS_FILE.pending"

# ---------------------------------------------------------------------------
# Data directory (ITREE_DATA_DIR in docker/defaults.env, untracked)
# ---------------------------------------------------------------------------

# Entries under the data directory. itree_paths turns them into the absolute
# paths ITREE_RUNTIME_ENV_FILE, ITREE_VOLUME_ROOT, ITREE_PGDATA_DIR,
# ITREE_BACKUP_ROOT, ITREE_IMAGES_CACHE_DIR and ITREE_CA_EXPORT_FILE.
# Runtime env generated on every start (mode 600); removed by "down".
ITREE_RUNTIME_ENV_NAME="compose.env"
# Persistent data, mounted as INVENTREE_EXT_VOLUME.
ITREE_VOLUME_NAME="volume"
# PostgreSQL data directory inside the volume. Keep in sync: PGDATA in
# docker-compose.yml.
ITREE_PGDATA_NAME="pgdb"
# Subdirectories of the volume created before the first start (relative to
# the volume). Keep in sync: volume mounts in docker-compose.yml.
ITREE_VOLUME_DIRS="static media redis caddy/data caddy/config caddy/log"
# Mode of a new volume, as in 2.0.x and the restore steps. Every container
# runs as the owner of the volume, so none needs more; the data directory
# itself (mode 700) keeps other users out.
ITREE_VOLUME_MODE=755
# Backups written by scripts/itree-backup.sh.
ITREE_BACKUP_NAME="backups"
# Image tarball cache used by "up".
ITREE_IMAGES_NAME="images"
# Default target of "export-ca" (public certificate).
ITREE_CA_EXPORT_NAME="root-ca.crt"

# Runtime paths of vl-itree 1.x in the repository root. The scripts refuse to
# run while one of them exists (docs/upgrade.md, "From 1.x to 2.0").
ITREE_LEGACY_SETTINGS_FILE="$project_root/.env.local"
ITREE_LEGACY_PATHS="inventree-volume inventree-dump docker-images"
# First line of the runtime .env that 1.x generated in the repository root.
ITREE_LEGACY_ENV_HEADER="# GENERATED by run-itree.sh"

# ---------------------------------------------------------------------------
# Services and containers
# ---------------------------------------------------------------------------

# Compose service names, used by "docker compose" commands and as host names
# on the Compose network. Keep in sync: service keys in docker-compose*.yml.
ITREE_SVC_DB="inventree-db"
ITREE_SVC_CACHE="inventree-cache"
ITREE_SVC_SERVER="inventree-server"
ITREE_SVC_WORKER="inventree-worker"
ITREE_SVC_PROXY="inventree-proxy"

# Ports inside the Compose network, fixed by the images. Rendered as
# INVENTREE_DB_PORT and INVENTREE_CACHE_PORT; not owner settings.
ITREE_DB_CONTAINER_PORT=5432
ITREE_CACHE_CONTAINER_PORT=6379

# Paths of foreign-owned data that "up" names when it refuses the volume
# (scripts/lib/ownership.sh).
ITREE_OWNER_SAMPLE=5

# Lines of "invoke static" output that "up" prints when the static file
# collection fails (on success the output is not shown).
ITREE_STATIC_LOG_TAIL=40

# "verify" (scripts/lib/verify.sh): seconds a single request may take, the
# paths it requests over the site URL, and the pattern of the web UI bundle
# that the web UI page names (a path under /static/).
ITREE_VERIFY_TIMEOUT=15
ITREE_VERIFY_API_PATH="/api/"
ITREE_VERIFY_WEB_PATH="/web/"
ITREE_VERIFY_ASSET_PATTERN="/static/[^\"' <>]*/index-[A-Za-z0-9_-]+\\.js"

# Instance names. With ITREE_INSTANCE empty (the default instance) the Compose
# project is "docker", the name earlier versions used, and each container is
# named like its service. A named instance uses its name as the project and as
# the container prefix, so a second stack can run on the same host.
ITREE_DEFAULT_PROJECT="docker"
ITREE_DEFAULT_CONTAINER_PREFIX="inventree"
ITREE_INSTANCE_PATTERN='^[a-z][a-z0-9-]{1,30}$'

# Container names, used by "docker exec", "docker cp" and "docker inspect".
# These are the default instance's names; itree_render replaces them for a
# named instance and writes them to the runtime env, where docker-compose.yml
# reads them as container_name.
ITREE_CT_DB="$ITREE_SVC_DB"
ITREE_CT_CACHE="$ITREE_SVC_CACHE"
ITREE_CT_SERVER="$ITREE_SVC_SERVER"
ITREE_CT_WORKER="$ITREE_SVC_WORKER"
ITREE_CT_PROXY="$ITREE_SVC_PROXY"

# Paths inside containers
# The whole data volume as mounted in the database container (keep in sync:
# inventree-db volume in docker-compose.yml).
ITREE_DB_DATA_DIR="/var/lib/postgresql/data"
# Root certificate of Caddy's internal CA (Caddy's /data is mounted from
# caddy/data in the volume).
ITREE_PROXY_CA_ROOT="/data/caddy/pki/authorities/local/root.crt"

# ---------------------------------------------------------------------------
# Images
# ---------------------------------------------------------------------------

# One "<PREFIX> <repository>" per line. Each prefix has <PREFIX>_TAG and
# <PREFIX>_DIGEST in docker/versions.env. Keep in sync: image: lines in
# docker-compose.yml.
ITREE_IMAGE_TABLE="INVENTREE inventree/inventree
POSTGRES postgres
REDIS redis
CADDY caddy"
# Floating tag used by deployments before tag pinning (read by "version").
ITREE_LEGACY_INVENTREE_IMAGE="inventree/inventree:stable"
# OCI label that carries the InvenTree version in the image.
ITREE_IMAGE_VERSION_LABEL="org.opencontainers.image.version"

# ---------------------------------------------------------------------------
# Configuration keys
# ---------------------------------------------------------------------------

# Keys that may also come from the process environment (credentials only).
ITREE_ENV_KEYS="INVENTREE_DB_PASSWORD INVENTREE_ADMIN_USER INVENTREE_ADMIN_EMAIL INVENTREE_ADMIN_PASSWORD"
# Keys owned by docker/versions.env; ignored when set in .env.
ITREE_PINNED_KEYS="INVENTREE_TAG INVENTREE_DIGEST POSTGRES_TAG POSTGRES_DIGEST REDIS_TAG REDIS_DIGEST CADDY_TAG CADDY_DIGEST"
# Keys computed by the launcher; ignored when set in .env. The project and
# container names follow ITREE_INSTANCE; database and cache hosts and ports
# are fixed by the Compose services.
ITREE_COMPUTED_KEYS="ITREE_RUNTIME_ENV_FILE INVENTREE_EXT_VOLUME INVENTREE_PROXY_TLS INVENTREE_SESSION_COOKIE_SECURE INVENTREE_DB_HOST INVENTREE_DB_PORT INVENTREE_CACHE_HOST INVENTREE_CACHE_PORT COMPOSE_PROJECT_NAME ITREE_CT_DB ITREE_CT_CACHE ITREE_CT_SERVER ITREE_CT_WORKER ITREE_CT_PROXY"
# Besides the keys of docker/defaults.env and the credential keys, .env may
# set any key with this prefix: InvenTree reads many more settings. Any other
# key draws a warning, because it is most likely a typo.
ITREE_PASSTHROUGH_PREFIX="INVENTREE_"

# ---------------------------------------------------------------------------
# Network
# ---------------------------------------------------------------------------

# Loopback address: forced bind address in --dev, and the Host header of the
# proxy's internal health check (always allowed in INVENTREE_ALLOWED_HOSTS).
# Keep in sync: the HTTP port binding in docker-compose.yml and the database
# port binding in docker-compose.db-port.yml.
ITREE_LOOPBACK_ADDR="127.0.0.1"

# ---------------------------------------------------------------------------
# Password policy
# ---------------------------------------------------------------------------

ITREE_MIN_SECRET_LENGTH=16
# Placeholder value; refused for a working instance.
ITREE_PLACEHOLDER="__CHANGE_ME__"
# Lower-case values refused as passwords.
ITREE_KNOWN_DEFAULTS="inventree pgpassword pguser postgres password admin administrator root secret changeme letmein"
# Random bytes for rotate-db-password; the password is their hex form
# (twice as many characters).
ITREE_GENERATED_PASSWORD_BYTES=32

# ---------------------------------------------------------------------------
# Backups (scripts/itree-backup.sh); paths relative to the data volume
# ---------------------------------------------------------------------------

ITREE_DUMP_TIMESTAMP_FORMAT="%Y%m%d-%H%M%S"
ITREE_DUMP_DB_FILE="db.dump"
ITREE_DUMP_KEYS_FILE="keys.tar.gz"
ITREE_DUMP_ASSETS_FILE="assets.tar.gz"
ITREE_DUMP_METADATA_FILE="metadata.txt"
ITREE_DUMP_CHECKSUM_FILE="SHA256SUMS"
# keys.tar.gz: the backup fails if one of these is missing. secret_key.txt
# peppers API tokens since InvenTree 1.6.0.
ITREE_BACKUP_REQUIRED_KEYS="secret_key.txt config.yaml"
# keys.tar.gz: included when present (OIDC signing key, plugin list, Caddy CA).
ITREE_BACKUP_OPTIONAL_KEYS="oidc.pem plugins.txt caddy/data"
# assets.tar.gz: included when present.
ITREE_BACKUP_ASSET_DIRS="media static plugins config"
# Services stopped during a backup.
ITREE_BACKUP_STOP_QUIESCED="$ITREE_SVC_WORKER $ITREE_SVC_SERVER"
ITREE_BACKUP_STOP_OFFLINE="$ITREE_SVC_PROXY $ITREE_SVC_WORKER $ITREE_SVC_SERVER $ITREE_SVC_CACHE"
