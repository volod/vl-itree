# shellcheck shell=bash
#
# Instance naming: the Compose project and the container names of the default
# instance or of a named one (ITREE_INSTANCE). Loaded by scripts/lib/common.sh;
# do not execute it.

# itree_instance NAME: set the Compose project and the container names for
# the default instance (empty NAME) or a named one, in the shell and in the
# rendered configuration.
itree_instance() {
  local instance="$1" project="$ITREE_DEFAULT_PROJECT" prefix="$ITREE_DEFAULT_CONTAINER_PREFIX"
  if [ -n "$instance" ]; then
    if [[ "$instance" =~ $ITREE_INSTANCE_PATTERN ]] && [ "$instance" != "$ITREE_DEFAULT_PROJECT" ] \
      && [ "$instance" != "$ITREE_DEFAULT_CONTAINER_PREFIX" ]; then
      project="$instance"
      prefix="$instance"
    else
      problem fatal "ITREE_INSTANCE must be empty, or lowercase letters, digits and '-' starting with a letter (not $ITREE_DEFAULT_PROJECT or $ITREE_DEFAULT_CONTAINER_PREFIX)"
    fi
  fi
  ITREE_CT_DB="$(itree_container_name "$prefix" "$ITREE_SVC_DB")"
  ITREE_CT_CACHE="$(itree_container_name "$prefix" "$ITREE_SVC_CACHE")"
  ITREE_CT_SERVER="$(itree_container_name "$prefix" "$ITREE_SVC_SERVER")"
  ITREE_CT_WORKER="$(itree_container_name "$prefix" "$ITREE_SVC_WORKER")"
  ITREE_CT_PROXY="$(itree_container_name "$prefix" "$ITREE_SVC_PROXY")"
  cfg_set COMPOSE_PROJECT_NAME "$project"
  cfg_set ITREE_CT_DB "$ITREE_CT_DB"
  cfg_set ITREE_CT_CACHE "$ITREE_CT_CACHE"
  cfg_set ITREE_CT_SERVER "$ITREE_CT_SERVER"
  cfg_set ITREE_CT_WORKER "$ITREE_CT_WORKER"
  cfg_set ITREE_CT_PROXY "$ITREE_CT_PROXY"
}

# itree_container_name PREFIX SERVICE: SERVICE with the default prefix
# replaced by PREFIX (inventree-db -> kn-test-db).
itree_container_name() {
  printf '%s%s\n' "$1" "${2#"$ITREE_DEFAULT_CONTAINER_PREFIX"}"
}

# itree_container SERVICE: the container name of SERVICE in this instance.
itree_container() {
  case "$1" in
    "$ITREE_SVC_DB") printf '%s\n' "$ITREE_CT_DB" ;;
    "$ITREE_SVC_CACHE") printf '%s\n' "$ITREE_CT_CACHE" ;;
    "$ITREE_SVC_SERVER") printf '%s\n' "$ITREE_CT_SERVER" ;;
    "$ITREE_SVC_WORKER") printf '%s\n' "$ITREE_CT_WORKER" ;;
    "$ITREE_SVC_PROXY") printf '%s\n' "$ITREE_CT_PROXY" ;;
    *) printf '%s\n' "$1" ;;
  esac
}
