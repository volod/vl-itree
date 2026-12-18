#!/usr/bin/env bash

set -euo pipefail

# Launcher for the vl-itree InvenTree stack (docker compose). The Makefile in
# the repository root is the usual entry point; "make help" lists the targets.
# - Builds the runtime env (ITREE_DATA_DIR/compose.env) from
#   docker/defaults.env, .env, the environment (credentials only) and
#   docker/versions.env
# - Refuses unsafe configurations before any container is started
# - Optionally preloads pinned images from a local tarball cache
# - Runs docker compose
#
# Constants (paths, service names, limits): scripts/lib/config.sh
# Documentation: README.md and docs/.

script_dir="$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd -P)"
project_root="$(dirname -- "$script_dir")"
# shellcheck source=scripts/lib/common.sh
. "$project_root/scripts/lib/common.sh"
# shellcheck source=scripts/lib/images.sh
. "$project_root/scripts/lib/images.sh"
# shellcheck source=scripts/lib/secrets.sh
. "$project_root/scripts/lib/secrets.sh"
# shellcheck source=scripts/lib/verify.sh
. "$project_root/scripts/lib/verify.sh"

usage() {
  cat <<USAGE
Usage: scripts/$(basename "$0") <command> [--dev]   (usually through make)

Commands:
  init                 Create .env from .env.example with a random database
                       password (refuses if .env exists)
  up [--dev]           Validate the configuration, start or update the stack,
                       wait until it is healthy and collect the static files
  check [--dev]        Validate the configuration and run "docker compose config"
                       without starting anything
  down                 Stop and remove the containers; removes the runtime env,
                       never .env or the data
  db-up                Start only the database container (restore, maintenance)
  ps                   Show the containers of this instance
  logs [SERVICE]       Follow the logs of the stack or of one service
  rotate-db-password   Set a new random PostgreSQL password with ALTER ROLE,
                       save it to .env and restart server and worker
  export-ca [FILE]     Copy the internal CA root certificate (TLS mode
                       "internal") to FILE (default: ITREE_DATA_DIR/$ITREE_CA_EXPORT_NAME)
  verify [--dev] [CA_FILE]
                       Check over the site URL that the running instance serves
                       its API (pinned version) and its web UI bundle; needs
                       curl; read-only (CA_FILE: CA to trust instead of the
                       exported internal CA or the system trust store)
  version              Show pinned image versions and the deployed version
  prune-images         Remove InvenTree images and cached tarballs of old pins
  help                 Show this help

Options:
  --dev   Development start: skips the password checks, forces the bind
          address to $ITREE_LOOPBACK_ADDR and, if needed, the site URL to
          http://localhost:<INVENTREE_HTTP_PORT>. Never use for a working
          instance. With verify: check the site URL that up --dev serves.
USAGE
}

# render_quiet: lenient render for commands that only need names and paths.
render_quiet() {
  if ! itree_render lenient 2>/dev/null; then
    err "ERROR: cannot read the configuration; run: make check"
    exit 1
  fi
}

provision_dirs() {
  local dir created=false
  if [ ! -d "$ITREE_VOLUME_ROOT" ]; then
    mkdir -p "$ITREE_VOLUME_ROOT"
    created=true
  fi
  if [ "$created" = true ]; then
    # PostgreSQL runs as another user and must traverse the volume.
    chmod "$ITREE_VOLUME_MODE" "$ITREE_VOLUME_ROOT"
  fi
  for dir in $ITREE_VOLUME_DIRS; do
    mkdir -p "$ITREE_VOLUME_ROOT/$dir"
  done
}

print_summary() {
  local http_port
  http_port="$(cfg_get INVENTREE_HTTP_PORT)"
  log "Site URL:    $(cfg_get INVENTREE_SITE_URL)"
  log "TLS mode:    $(cfg_get INVENTREE_PROXY_TLS)"
  if [ -n "$(cfg_get ITREE_INSTANCE)" ]; then
    log "Instance:    $(cfg_get ITREE_INSTANCE) (project $(cfg_get COMPOSE_PROJECT_NAME), containers $ITREE_CT_SERVER, ...)"
  fi
  log "HTTPS bind:  $(cfg_get INVENTREE_BIND_ADDR):$(cfg_get INVENTREE_HTTPS_PORT)"
  if [ "$(cfg_get INVENTREE_PROXY_TLS)" = none ]; then
    log "HTTP bind:   $ITREE_LOOPBACK_ADDR:$http_port (serves the site, loopback only)"
  else
    log "HTTP bind:   $ITREE_LOOPBACK_ADDR:$http_port (redirects to HTTPS, loopback only)"
  fi
  if [ -n "$(cfg_get INVENTREE_DB_HOST_PORT)" ]; then
    log "PostgreSQL:  $ITREE_LOOPBACK_ADDR:$(cfg_get INVENTREE_DB_HOST_PORT) (loopback only, user $(cfg_get INVENTREE_DB_USER), database $(cfg_get INVENTREE_DB_NAME))"
  fi
  log "Data:        $ITREE_DATA_ROOT"
  log "InvenTree:   $(itree_inventree_ref)"
}

render_for_start() {
  local dev="$1"
  if [ "$dev" = true ]; then
    warn "DEVELOPMENT MODE (--dev): password checks are skipped and the stack is bound to $ITREE_LOOPBACK_ADDR only."
    warn "Do not use --dev for a working instance. It uses the same data directory: $ITREE_VOLUME_ROOT"
    itree_render dev
  else
    itree_render strict
  fi
}

# collect_static: copy the static files of the running server image (web UI
# bundle, images, plugin assets) into the instance's static directory, which
# the proxy serves read-only. The image does not do it on start, and
# INVENTREE_AUTO_UPDATE only runs migrations; without these files the web UI
# shows INVE-E1. --clear (the default of "invoke static", explicit here)
# removes the files of an earlier image first, so the directory always matches
# the pinned one. Idempotent; exits on failure. The command logs every plugin
# at INFO level, so its output is shown only when it fails.
collect_static() {
  local output
  log "Collecting static files in $ITREE_CT_SERVER (invoke static --clear)"
  if output="$(itree_compose exec -T --user "$(itree_owner)" "$ITREE_SVC_SERVER" invoke static --clear 2>&1)"; then
    log "Static files collected into $ITREE_VOLUME_ROOT/static"
  else
    printf '%s\n' "$output" | tail -n "$ITREE_STATIC_LOG_TAIL" 1>&2
    err "ERROR: static file collection failed (step: invoke static in $ITREE_CT_SERVER)."
    err "The web UI shows INVE-E1 until it succeeds; the API is not affected."
    err "Retry with: make up    (or by hand: docker exec -u $(itree_owner) $ITREE_CT_SERVER invoke static --clear)"
    exit 1
  fi
}

cmd_up() {
  require_tools
  render_for_start "$1" || exit 1
  itree_require_plain_ids
  provision_dirs
  preload_images
  itree_require_own_data
  log "Starting InvenTree stack from $project_root"
  if ! itree_compose up -d --remove-orphans --wait; then
    err "ERROR: the stack did not become healthy (step: docker compose up --wait); static files were not collected."
    err "Check: make status; make logs SERVICE=$ITREE_SVC_SERVER. Then run make up again."
    exit 1
  fi
  collect_static
  print_summary
  log "InvenTree is running at $(cfg_get INVENTREE_SITE_URL)"
}

cmd_check() {
  require_tools
  render_for_start "$1" || exit 1
  itree_compose config --quiet
  itree_require_plain_ids
  print_summary
  log "Configuration OK (nothing was started)."
}

cmd_down() {
  require_tools
  itree_render lenient || true
  log "Stopping InvenTree stack from $project_root"
  # --volumes removes anonymous volumes only: every service keeps its data in
  # bind mounts under the data directory, which stays untouched.
  itree_compose down --remove-orphans --volumes
  rm -f "$ITREE_RUNTIME_ENV_FILE"
  log "Removed the runtime env (.env and the data are kept)"
}

cmd_db_up() {
  require_tools
  itree_render lenient || exit 1
  itree_require_plain_ids
  provision_dirs
  ensure_image "$(itree_image_repo POSTGRES)" "$(cfg_get POSTGRES_TAG)" "$(cfg_get POSTGRES_DIGEST)"
  itree_require_own_data
  itree_compose up -d --no-deps --wait "$ITREE_SVC_DB"
  log "Database container $ITREE_CT_DB is running; nothing else was started."
}

cmd_logs() {
  require_tools
  render_quiet
  itree_compose logs -f --tail=200 "$@"
}

cmd_export_ca() {
  local dest="${1:-$ITREE_CA_EXPORT_FILE}"
  require_tools
  itree_render lenient || exit 1
  if [ "$(cfg_get INVENTREE_PROXY_TLS)" != internal ]; then
    err "ERROR: export-ca applies to INVENTREE_TLS_MODE=internal with an https:// site URL only."
    exit 1
  fi
  if ! container_exists "$ITREE_CT_PROXY"; then
    err "ERROR: the $ITREE_CT_PROXY container does not exist; start the stack first (make up)."
    exit 1
  fi
  mkdir -p "$(dirname -- "$dest")"
  if ! docker cp "$ITREE_CT_PROXY:$ITREE_PROXY_CA_ROOT" "$dest" >/dev/null 2>&1; then
    err "ERROR: no internal CA root yet. Caddy creates it on the first HTTPS start; check: make logs SERVICE=$ITREE_SVC_PROXY"
    exit 1
  fi
  chmod 644 "$dest"
  log "Wrote the internal CA root certificate (public, not secret) to $dest"
  if command -v openssl >/dev/null 2>&1; then
    openssl x509 -in "$dest" -noout -subject -enddate -fingerprint -sha256
  fi
  log "Install it as a trusted CA on each client; see docs/network-tls.md, 'Client trust'."
}

cmd_version() {
  local repo tag digest label
  itree_render lenient >/dev/null 2>&1 || true
  log "Pinned images (docker/versions.env):"
  while read -r repo tag digest; do
    log "  $repo:$tag@$digest"
  done <<EOF
$(itree_images)
EOF
  if ! command -v docker >/dev/null 2>&1; then
    log "Deployed InvenTree: unknown (docker not available)"
    return 0
  fi
  if container_exists "$ITREE_CT_SERVER"; then
    label="$(itree_deployed_version "$ITREE_CT_SERVER")"
    log "Deployed InvenTree: ${label:-unknown} (container $ITREE_CT_SERVER, image $(docker inspect -f '{{.Config.Image}}' "$ITREE_CT_SERVER"))"
  elif docker image inspect "$ITREE_LEGACY_INVENTREE_IMAGE" >/dev/null 2>&1; then
    label="$(image_version_label "$ITREE_LEGACY_INVENTREE_IMAGE")"
    log "Deployed InvenTree: no container; cached $ITREE_LEGACY_INVENTREE_IMAGE is ${label:-unknown}"
  else
    log "Deployed InvenTree: unknown (no $ITREE_CT_SERVER container and no cached $ITREE_LEGACY_INVENTREE_IMAGE image)"
  fi
}

main() {
  local cmd="${1:-help}" dev=false arg max_args=0 rest=()
  if [ "$#" -gt 0 ]; then
    shift
  fi
  for arg in "$@"; do
    case "$arg" in
      --dev) dev=true ;;
      -h | --help) usage; exit 0 ;;
      *) rest+=("$arg") ;;
    esac
  done
  case "$cmd" in
    help | -h | --help) usage; exit 0 ;;
    init | up | check | down | db-up | ps | logs | rotate-db-password | export-ca | verify | version | prune-images) ;;
    *)
      err "Unknown command: $cmd"
      usage 1>&2
      exit 2
      ;;
  esac
  if [ "$dev" = true ] && [ "$cmd" != up ] && [ "$cmd" != check ] && [ "$cmd" != verify ]; then
    err "--dev is only valid with up, check or verify"
    exit 2
  fi
  case "$cmd" in
    export-ca | logs | verify) max_args=1 ;;
  esac
  if [ "${#rest[@]}" -gt "$max_args" ]; then
    err "Unexpected argument: ${rest[$max_args]}"
    usage 1>&2
    exit 2
  fi

  itree_prepare
  log "Project root: $project_root"
  case "$cmd" in
    init) cmd_init ;;
    up) cmd_up "$dev" ;;
    check) cmd_check "$dev" ;;
    down) cmd_down ;;
    db-up) cmd_db_up ;;
    ps) require_tools; render_quiet; itree_compose ps ;;
    logs) cmd_logs ${rest[@]+"${rest[@]}"} ;;
    rotate-db-password) cmd_rotate_db_password ;;
    export-ca) cmd_export_ca ${rest[@]+"${rest[@]}"} ;;
    verify) itree_verify "$dev" ${rest[@]+"${rest[@]}"} ;;
    version) cmd_version ;;
    prune-images) cmd_prune_images ;;
  esac
}

main "$@"
