# shellcheck shell=bash
#
# Data ownership: every container runs as ITREE_UID:ITREE_GID (by default the
# user who runs make), so everything under the data volume belongs to that
# user. Data that another owner wrote (vl-itree 2.0.x ran containers as root
# and as the image users of PostgreSQL and Redis) is refused, never changed.
# Loaded by scripts/lib/common.sh; do not execute it.

# render_owner: fill ITREE_UID and ITREE_GID with the ids of the current user
# when they are empty, and refuse values that are not numbers or that are
# root (PostgreSQL refuses to run as root, and root-owned data is what this
# setting avoids).
render_owner() {
  local key value
  for key in ITREE_UID ITREE_GID; do
    value="$(cfg_get "$key")"
    if [ -z "$value" ]; then
      if [ "$key" = ITREE_UID ]; then value="$(id -u)"; else value="$(id -g)"; fi
      cfg_set "$key" "$value"
    fi
    case "$value" in
      '' | *[!0-9]*) problem fatal "$key must be a numeric id" ;;
      0) problem fatal "$key is 0 (root): containers must not run as root. Run make as a regular user in the docker group, or set ITREE_UID and ITREE_GID in .env" ;;
    esac
  done
}

# itree_owner: "UID:GID" the containers run as (after itree_render).
itree_owner() {
  printf '%s:%s\n' "$(cfg_get ITREE_UID)" "$(cfg_get ITREE_GID)"
}

# itree_foreign_entries: print up to ITREE_OWNER_SAMPLE paths of the data
# volume (relative to it, the volume itself as ".") whose owner or group
# differs from ITREE_UID:ITREE_GID. A directory the current user cannot read
# is reported itself.
itree_foreign_entries() {
  [ -d "$ITREE_VOLUME_ROOT" ] || return 0
  # find exits non-zero on an unreadable directory; the listing is still valid.
  (
    cd "$ITREE_VOLUME_ROOT" || exit 0
    find . \( ! -user "$(cfg_get ITREE_UID)" -o ! -group "$(cfg_get ITREE_GID)" \) -print 2>/dev/null
    exit 0
  ) | awk -v n="$ITREE_OWNER_SAMPLE" 'NR <= n'  # reads to the end: no SIGPIPE under pipefail
}

# itree_require_own_data: refuse to start containers while the data volume
# holds files of another owner, typically written as root or as the image
# users of PostgreSQL and Redis by vl-itree 2.0.x. Such data is not changed
# here: the owner either keeps it (chown) or starts fresh (remove the volume).
# Exits with the commands for both.
itree_require_own_data() {
  local foreign owner
  foreign="$(itree_foreign_entries)"
  [ -n "$foreign" ] || return 0
  owner="$(itree_owner)"
  err "ERROR: the data volume holds files that do not belong to $owner, for example: $(printf '%s' "$foreign" | tr '\n' ' ')"
  err "Containers run as $owner (ITREE_UID, ITREE_GID) and need a volume of their own. Nothing was started."
  err "Usual causes: data from vl-itree 2.0.x, a restore run with sudo, or a docker exec into the server without -u $owner."
  err "Keep the data:  make down && sudo chown -R $owner $ITREE_VOLUME_ROOT"
  err "Start fresh:    make down && sudo rm -rf $ITREE_VOLUME_ROOT   (deletes the database, secret key and CA)"
  exit 1
}
