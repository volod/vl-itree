# shellcheck shell=bash
#
# Configuration rendering: merge docker/defaults.env, .env, the credential
# keys of the environment and docker/versions.env, validate the result and
# write the runtime env (ITREE_RUNTIME_ENV_FILE) for docker compose.
# Loaded by scripts/lib/common.sh; do not execute it.
# shellcheck disable=SC2154  # site_* are set by parse_site_url (checks.sh)

# itree_render MODE: merge and validate the configuration, then write the
# runtime env. MODE is one of:
#   strict  - working instance: every check is enforced
#   dev     - development: password checks become warnings, binding is forced
#             to loopback and a non-loopback site URL is replaced
#   lenient - maintenance (down, backup, rotation): problems are warnings
# Returns non-zero (after printing every problem) if the configuration is
# refused. Never prints secret values.
itree_render() {
  local mode="$1" k key
  ITREE_ERRORS=0
  # ITREE_FATAL and ITREE_ENFORCE_SECRETS steer problem() in checks.sh.
  # shellcheck disable=SC2034
  case "$mode" in
    strict) ITREE_FATAL=true; ITREE_ENFORCE_SECRETS=true ;;
    dev) ITREE_FATAL=true; ITREE_ENFORCE_SECRETS=false ;;
    lenient) ITREE_FATAL=false; ITREE_ENFORCE_SECRETS=false ;;
    *) err "itree_render: unknown mode $mode"; return 2 ;;
  esac
  for k in "$ITREE_DEFAULTS_FILE" "$ITREE_VERSIONS_FILE" "$ITREE_COMPOSE_FILE"; do
    if [ ! -f "$k" ]; then
      err "ERROR: required file not found: $k"
      return 1
    fi
  done

  render_sources || return 1
  render_pins
  itree_instance "$(cfg_get ITREE_INSTANCE)"
  render_network "$mode"
  render_tls
  render_hosts
  render_secrets
  render_owner
  render_computed

  # Every value goes into the runtime env inside single quotes.
  while IFS= read -r key; do
    [ -n "$key" ] || continue
    case "$(cfg_get "$key")" in
      *"'"*) problem fatal "$key contains a single quote, which the runtime env cannot carry" ;;
    esac
  done <<EOF
$(cfg_keys)
EOF

  if [ "$ITREE_ERRORS" -gt 0 ]; then
    err "Refusing to continue: $ITREE_ERRORS configuration problem(s). No containers were started or changed."
    return 1
  fi
  itree_write_env
}

# render_sources: defaults, .env, credential keys of the environment, pins.
render_sources() {
  local defaults parsed k key
  if ! defaults="$(kv_parse "$ITREE_DEFAULTS_FILE")"; then
    err "ERROR: cannot parse $ITREE_DEFAULTS_FILE"
    return 1
  fi
  ITREE_CFG="$(printf '%s\n' "$defaults" | kv_merge)"

  if [ -f "$ITREE_SETTINGS_FILE" ]; then
    if [ -n "$(find "$ITREE_SETTINGS_FILE" -prune \( -perm -040 -o -perm -004 \) 2>/dev/null)" ]; then
      warn ".env is readable by group or others; run: chmod 600 .env"
    fi
    if ! parsed="$(kv_parse "$ITREE_SETTINGS_FILE")"; then
      err "ERROR: cannot parse .env (see line numbers above)"
      return 1
    fi
    for k in $ITREE_PINNED_KEYS $ITREE_COMPUTED_KEYS; do
      if printf '%s\n' "$parsed" | grep -q "^$k="; then
        warn ".env sets $k, which is managed elsewhere; the value is ignored"
        parsed="$(printf '%s\n' "$parsed" | grep -v "^$k=" || true)"
      fi
    done
    while IFS= read -r key; do
      [ -n "$key" ] || continue
      if ! itree_known_key "$key" "$defaults"; then
        warn ".env sets $key, which is not a vl-itree setting (docker/defaults.env); check the name"
      fi
    done <<EOF
$(printf '%s\n' "$parsed" | cut -d= -f1)
EOF
    ITREE_CFG="$(printf '%s\n%s\n' "$ITREE_CFG" "$parsed" | kv_merge)"
  fi

  for k in $ITREE_ENV_KEYS; do
    if [ -n "${!k+x}" ]; then
      cfg_set "$k" "${!k}"
    fi
  done

  if ! parsed="$(kv_parse "$ITREE_VERSIONS_FILE")"; then
    err "ERROR: cannot parse $ITREE_VERSIONS_FILE"
    return 1
  fi
  ITREE_CFG="$(printf '%s\n%s\n' "$ITREE_CFG" "$parsed" | kv_merge)"
}

# itree_known_key KEY DEFAULTS: KEY is a default, a credential key or an
# InvenTree setting passed through to the application.
itree_known_key() {
  local key="$1" defaults="$2" k
  case "$key" in
    "$ITREE_PASSTHROUGH_PREFIX"*) return 0 ;;
  esac
  for k in $ITREE_ENV_KEYS; do
    [ "$k" = "$key" ] && return 0
  done
  printf '%s\n' "$defaults" | grep -q "^$key="
}

# render_pins: every image is pinned by exact tag and digest.
render_pins() {
  local k value
  for k in $(itree_image_prefixes); do
    value="$(cfg_get "${k}_TAG")"
    case "$value" in
      '' | stable | latest | *[!A-Za-z0-9._-]*)
        problem fatal "${k}_TAG in docker/versions.env must be an exact version tag (not stable or latest)"
        ;;
    esac
    value="$(cfg_get "${k}_DIGEST")"
    if ! printf '%s' "$value" | grep -Eq '^sha256:[0-9a-f]{64}$'; then
      problem fatal "${k}_DIGEST in docker/versions.env must be sha256:<64 hex digits>"
    fi
  done
}

# render_network MODE: ports, bind address and site URL.
render_network() {
  local mode="$1" http_port https_port db_port bind site_url
  http_port="$(cfg_get INVENTREE_HTTP_PORT)"
  https_port="$(cfg_get INVENTREE_HTTPS_PORT)"
  db_port="$(cfg_get INVENTREE_DB_HOST_PORT)"
  is_port "$http_port" || problem fatal "INVENTREE_HTTP_PORT must be a port number"
  is_port "$https_port" || problem fatal "INVENTREE_HTTPS_PORT must be a port number"
  if [ "$http_port" = "$https_port" ]; then
    problem fatal "INVENTREE_HTTP_PORT and INVENTREE_HTTPS_PORT must differ"
  fi
  compose_files=(-f "$ITREE_COMPOSE_FILE")
  if [ -n "$db_port" ]; then
    if ! is_port "$db_port"; then
      problem fatal "INVENTREE_DB_HOST_PORT must be empty or a port number"
    elif [ "$db_port" = "$http_port" ] || [ "$db_port" = "$https_port" ]; then
      problem fatal "INVENTREE_DB_HOST_PORT must differ from INVENTREE_HTTP_PORT and INVENTREE_HTTPS_PORT"
    else
      compose_files+=(-f "$ITREE_COMPOSE_DB_PORT_FILE")
    fi
  fi

  bind="$(cfg_get INVENTREE_BIND_ADDR)"
  if [ "$mode" = dev ]; then
    if [ "$bind" != "$ITREE_LOOPBACK_ADDR" ]; then
      warn "--dev: INVENTREE_BIND_ADDR '$bind' replaced by $ITREE_LOOPBACK_ADDR"
    fi
    bind="$ITREE_LOOPBACK_ADDR"
    cfg_set INVENTREE_BIND_ADDR "$bind"
  fi
  if ! is_ipv4 "$bind"; then
    problem fatal "INVENTREE_BIND_ADDR must be an IPv4 address (for example 127.0.0.1, a LAN address, or 0.0.0.0)"
  fi

  site_url="$(cfg_get INVENTREE_SITE_URL)"
  if [ "$mode" = dev ] && parse_site_url "$site_url" && ! is_loopback_host "$site_host"; then
    warn "--dev: INVENTREE_SITE_URL '$site_url' replaced by http://localhost:$http_port"
    site_url="http://localhost:$http_port"
    cfg_set INVENTREE_SITE_URL "$site_url"
  fi
  if ! parse_site_url "$site_url"; then
    problem fatal "INVENTREE_SITE_URL must look like https://host[:port] (no path, query, credentials or IPv6 literal)"
    site_scheme=""
  fi

  if [ "$site_scheme" = http ] && is_ipv4 "$bind" && ! is_loopback_ip "$bind"; then
    problem fatal "INVENTREE_BIND_ADDR '$bind' is not loopback but INVENTREE_SITE_URL uses http://. Remote access requires an https:// site URL."
  fi
  if [ "$site_scheme" = https ] && [ "$site_port" != "$https_port" ]; then
    problem fatal "INVENTREE_SITE_URL port $site_port must equal INVENTREE_HTTPS_PORT ($https_port)"
  fi
  if [ "$site_scheme" = http ] && [ "$site_port" != "$http_port" ]; then
    problem fatal "INVENTREE_SITE_URL port $site_port must equal INVENTREE_HTTP_PORT ($http_port)"
  fi
}

# render_tls: certificate mode and the owner TLS overlay.
render_tls() {
  local cert_file key_file
  if [ "$site_scheme" != https ]; then
    cfg_set INVENTREE_PROXY_TLS none
    cfg_set INVENTREE_SESSION_COOKIE_SECURE False
    return 0
  fi
  case "$(cfg_get INVENTREE_TLS_MODE)" in
    internal)
      cfg_set INVENTREE_PROXY_TLS internal
      ;;
    owner)
      cfg_set INVENTREE_PROXY_TLS owner
      cert_file="$(cfg_get INVENTREE_TLS_CERT_FILE)"
      key_file="$(cfg_get INVENTREE_TLS_KEY_FILE)"
      if itree_check_owner_tls "$cert_file" "$key_file"; then
        cfg_set INVENTREE_TLS_CERT_FILE "$(resolve_path "$cert_file")"
        cfg_set INVENTREE_TLS_KEY_FILE "$(resolve_path "$key_file")"
        compose_files+=(-f "$ITREE_COMPOSE_TLS_OWNER_FILE")
      fi
      ;;
    *)
      problem fatal "INVENTREE_TLS_MODE must be 'internal' or 'owner' for an https:// site URL"
      cfg_set INVENTREE_PROXY_TLS internal
      ;;
  esac
  cfg_set INVENTREE_SESSION_COOKIE_SECURE True
}

# render_hosts: Django host and origin lists, unless the owner set them.
render_hosts() {
  [ -n "$site_host" ] || return 0
  if [ -z "$(cfg_get INVENTREE_ALLOWED_HOSTS)" ]; then
    # ITREE_LOOPBACK_ADDR is the Host header of the proxy's internal :9090
    # health check; external requests cannot reach Django with it because
    # Caddy only routes the site host.
    if [ "$site_host" = "$ITREE_LOOPBACK_ADDR" ]; then
      cfg_set INVENTREE_ALLOWED_HOSTS "$site_host"
    else
      cfg_set INVENTREE_ALLOWED_HOSTS "$site_host,$ITREE_LOOPBACK_ADDR"
    fi
  fi
  if [ -z "$(cfg_get INVENTREE_TRUSTED_ORIGINS)" ]; then
    cfg_set INVENTREE_TRUSTED_ORIGINS "$(cfg_get INVENTREE_SITE_URL | sed 's:/*$::')"
  fi
}

# render_secrets: database password and the optional admin bootstrap.
render_secrets() {
  local value reason admin_user admin_email admin_pw
  value="$(cfg_get INVENTREE_DB_PASSWORD)"
  reason="$(secret_problem "$value" "$(cfg_get INVENTREE_DB_USER)")"
  if [ -n "$reason" ]; then
    if [ -f "$ITREE_SETTINGS_FILE" ]; then
      problem secret "INVENTREE_DB_PASSWORD $reason. Set a strong value in .env (existing instance: run 'make rotate-db-password')."
    else
      problem secret "INVENTREE_DB_PASSWORD $reason. Create .env with 'make init' (existing instance: run 'make rotate-db-password')."
    fi
  fi
  if [ -z "$value" ]; then
    # Compose cannot run without a value, even in dev or lenient mode.
    cfg_set INVENTREE_DB_PASSWORD "$ITREE_PLACEHOLDER"
  fi
  admin_user="$(cfg_get INVENTREE_ADMIN_USER)"
  admin_email="$(cfg_get INVENTREE_ADMIN_EMAIL)"
  admin_pw="$(cfg_get INVENTREE_ADMIN_PASSWORD)"
  if [ -n "$admin_user$admin_email$admin_pw" ]; then
    if [ -z "$admin_user" ] || [ -z "$admin_email" ]; then
      problem secret "INVENTREE_ADMIN_USER, INVENTREE_ADMIN_EMAIL and INVENTREE_ADMIN_PASSWORD must be set together"
    fi
    reason="$(secret_problem "$admin_pw" "$admin_user")"
    if [ -n "$reason" ]; then
      problem secret "INVENTREE_ADMIN_PASSWORD $reason"
    fi
  fi
}

# render_computed: paths, and hosts and ports fixed by the Compose services.
render_computed() {
  cfg_set ITREE_RUNTIME_ENV_FILE "$ITREE_RUNTIME_ENV_FILE"
  cfg_set INVENTREE_EXT_VOLUME "$ITREE_VOLUME_ROOT"
  cfg_set INVENTREE_DB_HOST "$ITREE_SVC_DB"
  cfg_set INVENTREE_DB_PORT "$ITREE_DB_CONTAINER_PORT"
  cfg_set INVENTREE_CACHE_HOST "$ITREE_SVC_CACHE"
  cfg_set INVENTREE_CACHE_PORT "$ITREE_CACHE_CONTAINER_PORT"
}

# itree_write_env: write the merged configuration to the runtime env (mode
# 600, every value single-quoted). An empty value means "unset" and is left
# out, so InvenTree never sees an empty setting. Creates the data directory
# if needed.
itree_write_env() {
  local tmp
  (umask 077 && mkdir -p "$ITREE_DATA_ROOT") || return 1
  tmp="$(umask 077 && mktemp "$ITREE_RUNTIME_ENV_FILE.tmp.XXXXXX")" || return 1
  {
    printf '# GENERATED by scripts/itree.sh - do not edit. Regenerated on every start.\n'
    printf '# Sources: docker/defaults.env, .env, environment, docker/versions.env.\n'
    printf '%s\n' "$ITREE_CFG" | awk -v q="'" '
      {
        eq = index($0, "=")
        if (eq == 0 || eq == length($0)) next
        print substr($0, 1, eq - 1) "=" q substr($0, eq + 1) q
      }
    '
  } >"$tmp"
  chmod 600 "$tmp"
  mv -f "$tmp" "$ITREE_RUNTIME_ENV_FILE"
}
