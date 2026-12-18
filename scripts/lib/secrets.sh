# shellcheck shell=bash
#
# Commands that write a secret to .env: "init" (a new .env with a random
# database password) and "rotate-db-password" (ALTER ROLE, then .env).
# Loaded by scripts/itree.sh after scripts/lib/common.sh; do not execute it.

generate_password() {
  # ITREE_GENERATED_PASSWORD_BYTES random bytes as hex (two characters each)
  local pw
  pw="$(dd if=/dev/urandom bs="$ITREE_GENERATED_PASSWORD_BYTES" count=1 2>/dev/null | od -An -tx1 | tr -d ' \n')"
  if [ "${#pw}" -ne $((ITREE_GENERATED_PASSWORD_BYTES * 2)) ]; then
    err "ERROR: could not generate a random password"
    return 1
  fi
  printf '%s' "$pw"
}

# write_setting SRC KEY VALUE OUT: write SRC to OUT (mode 600) with the first
# KEY= line replaced (or KEY appended), keeping every other line. The value
# reaches awk through the environment, never the command line.
write_setting() {
  local src="$1" key="$2" value="$3" out="$4"
  (umask 077 && : >"$out")
  chmod 600 "$out"
  if [ -f "$src" ]; then
    ITREE_NEW_VALUE="$value" awk -v k="$key" '
      {
        line = $0
        sub(/^[[:space:]]*(export[[:space:]]+)?/, "", line)
        if (index(line, k "=") == 1) {
          if (!done) print k "=" ENVIRON["ITREE_NEW_VALUE"]
          done = 1
          next
        }
        print
      }
      END { if (!done) print k "=" ENVIRON["ITREE_NEW_VALUE"] }
    ' "$src" >"$out"
  else
    {
      printf '# Owner settings for vl-itree (untracked). See .env.example.\n'
      ITREE_NEW_VALUE="$value" awk -v k="$key" 'BEGIN { print k "=" ENVIRON["ITREE_NEW_VALUE"] }'
    } >"$out"
  fi
}

cmd_init() {
  local pw tmp
  if [ -e "$ITREE_SETTINGS_FILE" ]; then
    err "ERROR: .env exists already; edit it instead (an existing database keeps its password: make rotate-db-password)."
    exit 1
  fi
  if db_initialized; then
    err "ERROR: $ITREE_PGDATA_DIR holds a database, which keeps its password; a new random one would not match."
    err "Create .env from .env.example by hand with the existing password, then run: make rotate-db-password"
    exit 1
  fi
  pw="$(generate_password)" || exit 1
  tmp="$ITREE_SETTINGS_PENDING_FILE"
  write_setting "$ITREE_EXAMPLE_FILE" INVENTREE_DB_PASSWORD "$pw" "$tmp"
  pw=""
  mv -f "$tmp" "$ITREE_SETTINGS_FILE"
  log "Created .env (mode 600) from .env.example with a random INVENTREE_DB_PASSWORD (not shown)."
  log "Review the other settings in .env (defaults: docker/defaults.env), then run: make check"
}

cmd_rotate_db_password() {
  local db_user db_name new_pw pending started_db=false apps_running=false ct
  require_tools
  itree_render lenient || exit 1
  if ! db_initialized; then
    err "ERROR: no PostgreSQL data directory at $ITREE_PGDATA_DIR."
    err "For a new instance set INVENTREE_DB_PASSWORD in .env instead (make init); PostgreSQL adopts it on first start."
    exit 1
  fi
  if [ -n "${INVENTREE_DB_PASSWORD+x}" ]; then
    err "ERROR: INVENTREE_DB_PASSWORD is set in the environment and would override .env."
    err "Unset it (unset INVENTREE_DB_PASSWORD) and run the rotation again."
    exit 1
  fi
  # Rotation recreates server and worker as ITREE_UID:ITREE_GID; they need a
  # volume that already belongs to them.
  itree_require_plain_ids
  itree_require_own_data
  pending="$ITREE_SETTINGS_PENDING_FILE"
  if [ -e "$pending" ]; then
    err "ERROR: $pending exists from an earlier run. Inspect it (it may hold the current password), then remove it."
    exit 1
  fi
  db_user="$(cfg_get INVENTREE_DB_USER)"
  db_name="$(cfg_get INVENTREE_DB_NAME)"

  for ct in "$ITREE_CT_SERVER" "$ITREE_CT_WORKER"; do
    if container_running "$ct"; then
      apps_running=true
    fi
  done
  if ! container_running "$ITREE_CT_DB"; then
    log "Starting the database container only"
    itree_compose up -d --no-deps --wait "$ITREE_SVC_DB"
    started_db=true
  fi

  new_pw="$(generate_password)"
  write_setting "$ITREE_SETTINGS_FILE" INVENTREE_DB_PASSWORD "$new_pw" "$pending"

  log "Setting a new password for database role '$db_user' (value not shown)"
  # The password reaches psql through the environment (docker exec -e NAME
  # copies the value from this process), never through a command line, and
  # statement logging is disabled for the session. psql connects through the
  # container's local socket, which the postgres image trusts.
  if ! ITREE_NEW_DB_PASSWORD="$new_pw" docker exec -i -e ITREE_NEW_DB_PASSWORD "$ITREE_CT_DB" \
    psql -X -q -v ON_ERROR_STOP=1 -v db_user="$db_user" -U "$db_user" -d "$db_name" >/dev/null <<'SQL'; then
SET log_statement = 'none';
SET log_min_error_statement = 'panic';
SET log_min_duration_statement = -1;
\getenv new_password ITREE_NEW_DB_PASSWORD
ALTER ROLE :"db_user" PASSWORD :'new_password';
SQL
    rm -f "$pending"
    err "ERROR: ALTER ROLE failed; the database password and .env are unchanged."
    exit 1
  fi
  new_pw=""

  if ! mv -f "$pending" "$ITREE_SETTINGS_FILE"; then
    err "ERROR: the database now uses the new password, but .env could not be updated."
    err "The new value is in $pending; move it to .env by hand."
    exit 1
  fi
  chmod 600 "$ITREE_SETTINGS_FILE"
  log "Saved the new password to .env"
  # Keep the runtime env in step with .env; "up" regenerates it anyway.
  itree_render lenient >/dev/null 2>&1 || true
  rotate_restart_apps "$apps_running" "$started_db"
  log "Database password rotated."
}

# rotate_restart_apps APPS_RUNNING STARTED_DB: bring server and worker onto
# the new password without an unplanned upgrade.
rotate_restart_apps() {
  local apps_running="$1" started_db="$2" pinned_ref running_ref
  pinned_ref="$(itree_inventree_ref)"
  running_ref="$(docker inspect -f '{{.Config.Image}}' "$ITREE_CT_SERVER" 2>/dev/null || true)"
  if [ "$apps_running" = true ] && [ "$running_ref" != "$pinned_ref" ]; then
    # Recreating would also switch to the pinned image and run migrations,
    # i.e. upgrade without a backup. Stop instead; the old containers cannot
    # open new database connections with the old password anyway.
    log "Server runs $running_ref, not the pinned $pinned_ref."
    log "Stopping server and worker instead of recreating them (no upgrade without a backup)."
    itree_compose stop "$ITREE_SVC_WORKER" "$ITREE_SVC_SERVER"
    log "Next: make backup-before-upgrade, then make up"
  elif [ "$apps_running" = true ]; then
    if itree_render strict; then
      log "Recreating server and worker with the new password"
      itree_compose up -d --no-deps --force-recreate "$ITREE_SVC_SERVER" "$ITREE_SVC_WORKER"
    else
      err "The password was rotated, but the configuration check failed, so server and worker were not restarted."
      err "Fix the problems above, then run: make up"
      exit 1
    fi
  else
    if [ "$started_db" = true ]; then
      log "Stopping the database container again"
      itree_compose stop "$ITREE_SVC_DB"
    fi
    log "Start the stack with: make up"
  fi
}
