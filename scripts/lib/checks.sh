# shellcheck shell=bash
#
# Validation helpers used by itree_render (scripts/lib/render.sh): problem
# reporting, password policy, addresses, ports, the site URL and owner TLS
# files. Loaded by scripts/lib/common.sh; do not execute it.
# shellcheck disable=SC2154  # project_root is set by the calling script

# Set by itree_render: whether "fatal" and "secret" problems are errors.
ITREE_FATAL=true
ITREE_ENFORCE_SECRETS=true

# Set by parse_site_url.
site_scheme=""
site_host=""
site_port=""

# problem LEVEL MESSAGE: LEVEL is "fatal" (always an error), "secret"
# (error only when secrets are enforced) or "warn".
problem() {
  local level="$1"
  shift
  case "$level" in
    fatal)
      if [ "$ITREE_FATAL" = true ]; then
        err "ERROR: $*"
        ITREE_ERRORS=$((ITREE_ERRORS + 1))
      else
        warn "$*"
      fi
      ;;
    secret)
      if [ "$ITREE_ENFORCE_SECRETS" = true ]; then
        err "ERROR: $*"
        ITREE_ERRORS=$((ITREE_ERRORS + 1))
      else
        warn "$*"
      fi
      ;;
    *)
      warn "$*"
      ;;
  esac
}

# secret_problem VALUE [USERNAME]: print why VALUE is not acceptable as a
# password, or nothing if it is. Never prints VALUE.
secret_problem() {
  local value="$1" user="${2:-}" lower d
  if [ -z "$value" ]; then
    printf 'is missing or empty'
    return 0
  fi
  lower="$(printf '%s' "$value" | tr '[:upper:]' '[:lower:]')"
  case "$lower" in
    *change_me* | *changeme* | "<"*">")
      printf 'is still a placeholder'
      return 0
      ;;
  esac
  for d in $ITREE_KNOWN_DEFAULTS; do
    if [ "$lower" = "$d" ]; then
      printf 'equals a well-known default value'
      return 0
    fi
  done
  if [ -n "$user" ] && [ "$lower" = "$(printf '%s' "$user" | tr '[:upper:]' '[:lower:]')" ]; then
    printf 'equals the user name'
    return 0
  fi
  if [ "${#value}" -lt "$ITREE_MIN_SECRET_LENGTH" ]; then
    printf 'is shorter than %s characters' "$ITREE_MIN_SECRET_LENGTH"
    return 0
  fi
  case "$value" in
    *[[:space:]\'\"\\\`\$#]*)
      printf 'contains a forbidden character (whitespace, quote, backslash, backtick, $ or #)'
      return 0
      ;;
  esac
  return 0
}

is_ipv4() {
  local ip="$1" part
  case "$ip" in
    *[!0-9.]* | .* | *. | *..*) return 1 ;;
  esac
  local IFS=.
  # shellcheck disable=SC2086
  set -- $ip
  [ "$#" -eq 4 ] || return 1
  for part in "$@"; do
    [ "${#part}" -le 3 ] || return 1
    [ "$part" -le 255 ] 2>/dev/null || return 1
  done
  return 0
}

is_loopback_ip() {
  is_ipv4 "$1" && case "$1" in 127.*) return 0 ;; *) return 1 ;; esac
}

is_loopback_host() {
  case "$1" in
    localhost | *.localhost) return 0 ;;
  esac
  is_loopback_ip "$1"
}

is_port() {
  case "$1" in
    '' | *[!0-9]*) return 1 ;;
  esac
  [ "$1" -ge 1 ] && [ "$1" -le 65535 ]
}

# resolve_path PATH: print the absolute, symlink-free path of an existing file.
resolve_path() {
  local target="$1" dir base
  while [ -L "$target" ]; do
    dir="$(cd -P -- "$(dirname -- "$target")" && pwd)"
    target="$(readlink -- "$target")"
    case "$target" in
      /*) ;;
      *) target="$dir/$target" ;;
    esac
  done
  dir="$(cd -P -- "$(dirname -- "$target")" && pwd)" || return 1
  base="$(basename -- "$target")"
  printf '%s/%s\n' "$dir" "$base"
}

# parse_site_url URL: set site_scheme, site_host, site_port.
parse_site_url() {
  local url="$1" rest
  site_scheme=""
  site_host=""
  site_port=""
  case "$url" in
    http://*) site_scheme=http; rest="${url#http://}" ;;
    https://*) site_scheme=https; rest="${url#https://}" ;;
    *) return 1 ;;
  esac
  rest="${rest%/}"
  case "$rest" in
    '' | */* | *\?* | *\#* | *@* | \[*) return 1 ;;
  esac
  case "$rest" in
    *:*) site_host="${rest%%:*}"; site_port="${rest#*:}" ;;
    *)
      site_host="$rest"
      if [ "$site_scheme" = https ]; then site_port=443; else site_port=80; fi
      ;;
  esac
  case "$site_host" in
    '' | *[!A-Za-z0-9.-]* | -* | .*) return 1 ;;
  esac
  is_port "$site_port"
}

# itree_check_owner_tls CERT KEY: validate owner-supplied certificate files.
itree_check_owner_tls() {
  local cert="$1" key="$2" f real ok=0
  for f in "$cert" "$key"; do
    case "$f" in
      '')
        problem fatal "INVENTREE_TLS_MODE=owner needs INVENTREE_TLS_CERT_FILE and INVENTREE_TLS_KEY_FILE"
        return 1
        ;;
      /*) ;;
      *)
        problem fatal "TLS certificate and key paths must be absolute: $f"
        ok=1
        continue
        ;;
    esac
    if [ ! -f "$f" ]; then
      problem fatal "TLS file not found or not a regular file: $f"
      ok=1
      continue
    fi
    real="$(resolve_path "$f")"
    case "$real/" in
      "$project_root"/*)
        problem fatal "TLS file must live outside the repository: $f"
        ok=1
        ;;
    esac
  done
  [ "$ok" -eq 0 ] || return 1

  if [ -n "$(find "$key" -prune -perm -004 2>/dev/null)" ]; then
    problem fatal "TLS key file is world-readable; run: chmod 600 $key"
    return 1
  fi
  if ! command -v openssl >/dev/null 2>&1; then
    warn "openssl not found; skipping certificate checks"
    return 0
  fi
  if [ -r "$cert" ]; then
    itree_check_owner_cert "$cert" "$key" || return 1
  else
    warn "cannot read $cert as $(id -un); skipping certificate checks"
  fi
  return 0
}

# itree_check_owner_cert CERT KEY: openssl checks of a readable certificate.
itree_check_owner_cert() {
  local cert="$1" key="$2" out cert_pub key_pub
  if ! openssl x509 -in "$cert" -noout >/dev/null 2>&1; then
    problem fatal "INVENTREE_TLS_CERT_FILE is not a PEM certificate"
    return 1
  fi
  if ! openssl x509 -in "$cert" -noout -checkend 0 >/dev/null 2>&1; then
    problem fatal "the TLS certificate has expired"
  fi
  if is_ipv4 "$site_host"; then
    out="$(openssl x509 -in "$cert" -noout -checkip "$site_host" 2>/dev/null || true)"
  else
    out="$(openssl x509 -in "$cert" -noout -checkhost "$site_host" 2>/dev/null || true)"
  fi
  case "$out" in
    *"does match"*) ;;
    *) problem fatal "the TLS certificate does not cover '$site_host' from INVENTREE_SITE_URL" ;;
  esac
  if [ -r "$key" ]; then
    cert_pub="$(openssl x509 -in "$cert" -noout -pubkey 2>/dev/null | openssl sha256 2>/dev/null || true)"
    key_pub="$(openssl pkey -in "$key" -pubout 2>/dev/null | openssl sha256 2>/dev/null || true)"
    if [ -z "$key_pub" ] || [ "$cert_pub" != "$key_pub" ]; then
      problem fatal "INVENTREE_TLS_KEY_FILE does not match INVENTREE_TLS_CERT_FILE"
    fi
  fi
}
