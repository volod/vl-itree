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

# itree_docker_userns: how the Docker daemon maps container ids to host ids,
# from the security options of "docker info": "rootless", "userns-remap", or
# empty for the plain mapping (container id N is host id N). Empty as well
# when docker info cannot be read: the start that follows fails on its own.
itree_docker_userns() {
  local opts
  opts="$(docker info --format '{{json .SecurityOptions}}' 2>/dev/null)" || return 0
  case "$opts" in
    *'"name=rootless'*) printf 'rootless\n' ;;
    *'"name=userns'*) printf 'userns-remap\n' ;;
  esac
}

# itree_require_plain_ids: refuse a Docker daemon that maps container ids to
# other host ids, before anything is created, pulled or started. There the
# data cannot belong to ITREE_UID:ITREE_GID (record 0006):
# - rootless: only container root maps to the user, and PostgreSQL refuses
#   to run as root, so its data would belong to a subordinate id;
# - userns-remap: every container id, root included, maps to a subordinate
#   id. Opting the containers out (userns_mode: host) would undo the
#   isolation the owner configured, so vl-itree does not do it.
# Without the refusal the database fails its health check after a timeout,
# because the container user cannot write the volume.
itree_require_plain_ids() {
  local mode owner how
  mode="$(itree_docker_userns)"
  [ -n "$mode" ] || return 0
  owner="$(itree_owner)"
  how="with $mode"
  if [ "$mode" = rootless ]; then how=rootless; fi
  err "ERROR: the Docker daemon runs $how, which vl-itree does not support. Nothing was created or started."
  if [ "$mode" = rootless ]; then
    err "Under rootless Docker only container root maps to your user; the container id $owner is a subordinate id of the host."
    err "PostgreSQL refuses to run as root, so its data could never belong to you."
    err "Use the system Docker daemon with your user in the docker group (unset DOCKER_HOST, or: docker context use default)."
  else
    err "With userns-remap every container id, root included, maps to a subordinate id of the host, so no container can write files of $owner."
    err "Use a Docker daemon without \"userns-remap\" in its daemon.json. vl-itree does not opt its containers out (userns_mode: host): that would undo the isolation the daemon is configured for."
  fi
  err "See docs/configuration.md, section 'Data ownership'."
  exit 1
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
