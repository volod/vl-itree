# shellcheck shell=bash
#
# Shared helpers for scripts/itree.sh and scripts/itree-backup.sh.
# Source this file after setting "project_root"; do not execute it. It loads
# the constants (config.sh) and the validation and rendering helpers.
#
# Configuration is merged, never sourced: files are parsed as KEY=VALUE text so
# that nothing in .env can run as shell code. Secret values are kept in shell
# variables and files with mode 0600 and are never printed. Error messages
# name the offending key, never its value.

: "${project_root:?set project_root before sourcing scripts/lib/common.sh}"
itree_lib_dir="$project_root/scripts/lib"
# shellcheck source=scripts/lib/config.sh
. "$itree_lib_dir/config.sh"

# State filled by itree_paths and itree_render.
ITREE_CFG=""
ITREE_ERRORS=0
ITREE_DATA_ROOT=""
ITREE_RUNTIME_ENV_FILE=""
ITREE_VOLUME_ROOT=""
ITREE_PGDATA_DIR=""
ITREE_BACKUP_ROOT=""
ITREE_IMAGES_CACHE_DIR=""
ITREE_CA_EXPORT_FILE=""
compose_files=()

log() {
  printf '%s\n' "$*"
}

err() {
  printf '%s\n' "$*" 1>&2
}

warn() {
  printf 'WARNING: %s\n' "$*" 1>&2
}

version_ge() {
  # Returns 0 if $1 >= $2 (dotted versions)
  [ "$(printf '%s\n' "$1" "$2" | sort -V | tail -n1)" = "$1" ]
}

require_tools() {
  if ! command -v docker >/dev/null 2>&1; then
    err "Docker is not installed or not in PATH"
    exit 1
  fi
  local raw_version version_number
  if ! raw_version="$(docker compose version 2>/dev/null | tr -d '\r')"; then
    err "Docker Compose v2 (docker compose) is required"
    exit 1
  fi
  version_number="$(printf '%s' "$raw_version" | sed -nE 's/.*v?([0-9]+\.[0-9]+\.[0-9]+).*/\1/p')"
  if [ -z "$version_number" ]; then
    err "Unable to parse Docker Compose version from: $raw_version"
    exit 1
  fi
  if ! version_ge "$version_number" "$ITREE_MIN_COMPOSE_VERSION"; then
    err "Docker Compose v$ITREE_MIN_COMPOSE_VERSION or newer required (healthcheck-gated depends_on, --wait), found v$version_number"
    exit 1
  fi
}

# ---------------------------------------------------------------------------
# KEY=VALUE parsing and merging
# ---------------------------------------------------------------------------

# kv_parse FILE: print normalized KEY=VALUE lines. Blank lines and comments are
# skipped, an optional "export " prefix is dropped, one pair of surrounding
# quotes is removed, and " #..." is stripped from unquoted values. Lines are
# never echoed in diagnostics, because they may hold secrets.
kv_parse() {
  awk -v q="'" -v file="$(basename -- "$1")" '
    { sub(/\r$/, "") }
    /^[[:space:]]*(#|$)/ { next }
    {
      line = $0
      sub(/^[[:space:]]*/, "", line)
      sub(/^export[[:space:]]+/, "", line)
      eq = index(line, "=")
      if (eq == 0) {
        printf "%s:%d: line has no \"=\"\n", file, FNR > "/dev/stderr"
        bad = 1
        next
      }
      key = substr(line, 1, eq - 1)
      val = substr(line, eq + 1)
      sub(/[[:space:]]+$/, "", key)
      if (key !~ /^[A-Za-z_][A-Za-z0-9_]*$/) {
        printf "%s:%d: invalid variable name\n", file, FNR > "/dev/stderr"
        bad = 1
        next
      }
      sub(/^[[:space:]]+/, "", val)
      sub(/[[:space:]]+$/, "", val)
      first = substr(val, 1, 1)
      last = substr(val, length(val), 1)
      if (length(val) >= 2 && first == last && (first == q || first == "\"")) {
        val = substr(val, 2, length(val) - 2)
      } else {
        sub(/[[:space:]]+#.*$/, "", val)
      }
      print key "=" val
    }
    END { exit bad }
  ' "$1"
}

# kv_merge: read KEY=VALUE lines on stdin; the last value of a key wins and
# keys keep the order in which they first appeared.
kv_merge() {
  awk '
    {
      eq = index($0, "=")
      if (eq == 0) next
      k = substr($0, 1, eq - 1)
      if (!(k in v)) order[++n] = k
      v[k] = substr($0, eq + 1)
    }
    END { for (i = 1; i <= n; i++) print order[i] "=" v[order[i]] }
  '
}

# kv_value KEY: print the value of KEY from KEY=VALUE lines on stdin.
kv_value() {
  awk -v k="$1" '
    index($0, k "=") == 1 { v = substr($0, length(k) + 2); f = 1 }
    END { if (f) print v }
  '
}

# cfg_get KEY: print the merged value of KEY (empty if unset).
cfg_get() {
  printf '%s\n' "$ITREE_CFG" | kv_value "$1"
}

# cfg_set KEY VALUE
cfg_set() {
  ITREE_CFG="$(printf '%s\n%s=%s\n' "$ITREE_CFG" "$1" "$2" | kv_merge)"
}

cfg_keys() {
  printf '%s\n' "$ITREE_CFG" | cut -d= -f1
}

# ---------------------------------------------------------------------------
# Layout
# ---------------------------------------------------------------------------

# itree_paths: resolve ITREE_DATA_DIR (docker/defaults.env, overridden by
# .env) and set the absolute runtime paths. A relative value is taken from
# the repository root. Parse errors are reported later by itree_render.
# shellcheck disable=SC2034  # the paths are used by the commands
itree_paths() {
  local dir=""
  dir="$({
    kv_parse "$ITREE_DEFAULTS_FILE"
    if [ -f "$ITREE_SETTINGS_FILE" ]; then kv_parse "$ITREE_SETTINGS_FILE"; fi
  } 2>/dev/null | kv_merge | kv_value ITREE_DATA_DIR)" || true
  case "$dir" in
    '')
      err "ERROR: ITREE_DATA_DIR is empty; set a directory in .env or keep the default of docker/defaults.env"
      return 1
      ;;
    *"'"* | *'"'*)
      err "ERROR: ITREE_DATA_DIR must not contain quotes"
      return 1
      ;;
    /*) ;;
    *) dir="$project_root/$dir" ;;
  esac
  while [ "$dir" != / ] && [ "${dir%/}" != "$dir" ]; do
    dir="${dir%/}"
  done
  case "$dir" in
    / | "$project_root" | "$project_root/." | "$ITREE_DOCKER_DIR" | "$ITREE_DOCKER_DIR"/* | "$itree_lib_dir" | "$project_root/scripts" | "$project_root/scripts"/*)
      err "ERROR: ITREE_DATA_DIR must be a directory of its own, not the repository root, docker/ or scripts/"
      return 1
      ;;
  esac
  ITREE_DATA_ROOT="$dir"
  ITREE_RUNTIME_ENV_FILE="$dir/$ITREE_RUNTIME_ENV_NAME"
  ITREE_VOLUME_ROOT="$dir/$ITREE_VOLUME_NAME"
  ITREE_PGDATA_DIR="$ITREE_VOLUME_ROOT/$ITREE_PGDATA_NAME"
  ITREE_BACKUP_ROOT="$dir/$ITREE_BACKUP_NAME"
  ITREE_IMAGES_CACHE_DIR="$dir/$ITREE_IMAGES_NAME"
  ITREE_CA_EXPORT_FILE="$dir/$ITREE_CA_EXPORT_NAME"
}

# itree_check_layout: refuse a checkout that still holds vl-itree 1.x runtime
# files in its root, so a 2.x start never creates a second, empty instance
# beside the old data.
itree_check_layout() {
  local found=() p first=""
  if [ -e "$ITREE_LEGACY_SETTINGS_FILE" ]; then
    found+=("$(basename -- "$ITREE_LEGACY_SETTINGS_FILE")")
  fi
  for p in $ITREE_LEGACY_PATHS; do
    if [ -e "$project_root/$p" ]; then
      found+=("$p/")
    fi
  done
  if [ -f "$ITREE_SETTINGS_FILE" ]; then
    IFS= read -r first <"$ITREE_SETTINGS_FILE" || true
    case "$first" in
      "$ITREE_LEGACY_ENV_HEADER"*) found+=(".env (generated by 1.x)") ;;
    esac
  fi
  if [ "${#found[@]}" -gt 0 ]; then
    err "ERROR: the repository root holds vl-itree 1.x runtime files: ${found[*]}"
    err "Move them to the 2.x layout first: docs/upgrade.md, section 'From 1.x to 2.0'."
    return 1
  fi
}

# itree_prepare: resolve the layout for a command; exits on a problem.
itree_prepare() {
  itree_paths || exit 1
  itree_check_layout || exit 1
}

# ---------------------------------------------------------------------------
# Docker helpers
# ---------------------------------------------------------------------------

# itree_compose ARGS...: run docker compose against the rendered runtime env.
# Keys of the rendered configuration are removed from the environment first,
# so a stray exported variable cannot override validated values.
itree_compose() {
  (
    # Some rendered keys are also shell variables (ITREE_RUNTIME_ENV_FILE,
    # ITREE_CT_*); keep what docker compose needs before unsetting them.
    env_file="$ITREE_RUNTIME_ENV_FILE"
    while IFS= read -r key; do
      [ -n "$key" ] && unset "$key"
    done <<EOF
$(cfg_keys)
EOF
    unset COMPOSE_FILE COMPOSE_PROFILES COMPOSE_PROJECT_NAME
    cd "$project_root" || exit 1
    exec docker compose --env-file "$env_file" "${compose_files[@]}" "$@"
  )
}

# Image prefixes from ITREE_IMAGE_TABLE (INVENTREE POSTGRES ...).
itree_image_prefixes() {
  printf '%s\n' "$ITREE_IMAGE_TABLE" | awk 'NF { print $1 }'
}

# Pinned image references, one "repo tag digest" per line.
itree_images() {
  local prefix repo
  while read -r prefix repo; do
    [ -n "$prefix" ] || continue
    printf '%s %s %s\n' "$repo" "$(cfg_get "${prefix}_TAG")" "$(cfg_get "${prefix}_DIGEST")"
  done <<EOF
$ITREE_IMAGE_TABLE
EOF
}

# itree_image_repo PREFIX: repository of PREFIX in ITREE_IMAGE_TABLE.
itree_image_repo() {
  printf '%s\n' "$ITREE_IMAGE_TABLE" | awk -v p="$1" '$1 == p { print $2 }'
}

# Pinned reference of the InvenTree image (repo:tag@digest).
itree_inventree_ref() {
  printf '%s:%s@%s' "$(itree_image_repo INVENTREE)" "$(cfg_get INVENTREE_TAG)" "$(cfg_get INVENTREE_DIGEST)"
}

image_version_label() {
  docker image inspect -f "{{index .Config.Labels \"$ITREE_IMAGE_VERSION_LABEL\"}}" "$1" 2>/dev/null || true
}

# itree_deployed_version CONTAINER: InvenTree version of the container's
# image: its OCI version label or, when a release ships an empty label
# (1.7.6), the tag of the pinned reference repo:tag@digest. Empty if unknown.
itree_deployed_version() {
  local label ref
  label="$(image_version_label "$(docker inspect -f '{{.Image}}' "$1" 2>/dev/null || true)")"
  if [ -z "$label" ]; then
    ref="$(docker inspect -f '{{.Config.Image}}' "$1" 2>/dev/null || true)"
    label="$(printf '%s' "${ref%@*}" | sed -n 's/.*:\([^:/]*\)$/\1/p')"
  fi
  printf '%s' "$label"
}

container_running() {
  [ "$(docker inspect -f '{{.State.Running}}' "$1" 2>/dev/null || true)" = true ]
}

container_exists() {
  docker inspect "$1" >/dev/null 2>&1
}

# The PostgreSQL data directory is owned by the container's postgres user and
# is usually unreadable from the host; treat "exists but unreadable" as
# initialized.
db_initialized() {
  local pgdata="$ITREE_PGDATA_DIR"
  [ -d "$pgdata" ] || return 1
  if [ -r "$pgdata" ] && [ -x "$pgdata" ]; then
    [ -f "$pgdata/PG_VERSION" ]
  else
    return 0
  fi
}

sha256_file() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$@"
  else
    shasum -a 256 "$@"
  fi
}

# shellcheck source=scripts/lib/checks.sh
. "$itree_lib_dir/checks.sh"
# shellcheck source=scripts/lib/instance.sh
. "$itree_lib_dir/instance.sh"
# shellcheck source=scripts/lib/render.sh
. "$itree_lib_dir/render.sh"
# shellcheck source=scripts/lib/ownership.sh
. "$itree_lib_dir/ownership.sh"
