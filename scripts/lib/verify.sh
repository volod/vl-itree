# shellcheck shell=bash
#
# "verify": read-only HTTP checks that a running instance serves both its API
# and its web UI over the site URL (scripts/itree.sh verify, make verify).
# Loaded by scripts/itree.sh after common.sh; do not execute it.
#
# The checks use curl on the host and no docker call. curl connects to the
# published port of this host (the bind address; 0.0.0.0 means loopback),
# whatever the site host resolves to elsewhere, and sends the site host as
# the TLS server name and the Host header. The certificate is verified
# against CA_FILE when given, else the exported internal CA (TLS mode
# internal) or the system trust store (TLS mode owner).
#   1. GET <site>/api/: HTTP 200 and the JSON answer of InvenTree; reports the
#      version and the API version. The version must equal the pinned
#      INVENTREE_TAG: another one means a container of an earlier pin runs.
#   2. GET <site>/web/: the page names the web UI bundle (index-*.js). The
#      server renders the page from the image, so it names the bundle even
#      when the static directory is empty.
#   3. GET that asset: HTTP 200 and a non-empty body. It fails when the static
#      files were not collected (the web UI shows INVE-E1).
# No login, no cookies, no data access. Like every command it renders the
# runtime env first; nothing else is written.
# shellcheck disable=SC2154  # site_* are set by parse_site_url (checks.sh)

verify_failed=0
verify_curl_args=()

verify_ok() {
  log "OK    $*"
}

verify_fail() {
  verify_failed=$((verify_failed + 1))
  err "FAIL  $1"
  shift
  local line
  for line in "$@"; do
    err "      $line"
  done
}

# verify_curl ARGS...: curl with the fixed options of this run. -q must come
# first: it ignores ~/.curlrc, so the owner's curl settings cannot change
# what is checked. Never prints curl's own diagnostics (exit code only).
verify_curl() {
  curl -q --silent "${verify_curl_args[@]}" "$@" 2>/dev/null
}

# verify_transport_error RC STEP: explain a curl failure that no HTTP status
# describes (connection, TLS, timeout), then exit: the next steps would fail
# the same way.
verify_transport_error() {
  local rc="$1" step="$2" ca="$3"
  case "$rc" in
    7)
      verify_fail "$step: cannot connect to $verify_addr:$site_port" \
        "Is the stack running? Check: make status; then make up." ;;
    28)
      verify_fail "$step: no answer within $ITREE_VERIFY_TIMEOUT s from $verify_addr:$site_port" \
        "Check: make status; make logs SERVICE=$ITREE_SVC_PROXY" ;;
    35)
      verify_fail "$step: the TLS handshake with $verify_addr:$site_port failed (curl exit $rc)" \
        "Is the stack running with this site URL? A stack started with up-dev serves plain HTTP: make verify-dev" ;;
    51 | 60 | 77 | 83 | 90 | 91)
      if [ "$(cfg_get INVENTREE_PROXY_TLS)" = internal ] && [ -z "$ca" ]; then
        verify_fail "$step: the certificate of $site_host does not verify against $verify_ca" \
          "If the internal CA changed (fresh volume, restore), export it again: make export-ca"
      else
        verify_fail "$step: the certificate of $site_host does not verify (curl exit $rc)" \
          "Check the certificate chain and its host name, or pass the issuing CA: make verify CA_FILE=path"
      fi ;;
    *)
      verify_fail "$step: curl failed (exit $rc) for $site_scheme://$site_host:$site_port" ;;
  esac
  err "Verify failed: $(cfg_get INVENTREE_SITE_URL) was not checked to the end."
  exit 1
}

# verify_get PATH STEP: GET PATH; sets verify_status and verify_body.
verify_get() {
  local rc=0 out
  out="$(verify_curl -w '\n%{http_code}' "$site_scheme://$site_host:$site_port$1")" || rc=$?
  if [ "$rc" -ne 0 ]; then
    verify_transport_error "$rc" "$2" "$verify_ca_arg"
  fi
  verify_status="${out##*$'\n'}"
  verify_body="${out%$'\n'*}"
}

# verify_status_hint STATUS: what an operator checks for an HTTP status.
verify_status_hint() {
  case "$1" in
    400) printf '%s' "The server refused the host name $site_host; check INVENTREE_SITE_URL and INVENTREE_ALLOWED_HOSTS." ;;
    502 | 503 | 504) printf '%s' "The proxy cannot reach the server. Check: make status; make logs SERVICE=$ITREE_SVC_SERVER" ;;
    *) printf '%s' "Check: make logs SERVICE=$ITREE_SVC_SERVER" ;;
  esac
}

# verify_flat_json: the JSON object in verify_body with every nested array
# and object replaced by null, so that only top-level keys remain: the
# plugins of /api/ carry "version" keys of their own. Text only, no python.
verify_flat_json() {
  printf '%s' "$verify_body" | tr -d '\n' \
    | sed -E ':a
s/\[[^][]*\]/null/g
s/(: *)\{[^{}]*\}/\1null/g
ta'
}

# verify_json_string KEY / verify_json_value KEY: a top-level string, or a
# number or literal, of the JSON object in verify_body.
verify_json_string() {
  verify_flat_json | sed -nE "s/.*\"$1\": *\"([^\"]*)\".*/\1/p"
}

verify_json_value() {
  verify_flat_json | sed -nE "s/.*\"$1\": *([A-Za-z0-9.]+).*/\1/p"
}

verify_api() {
  local step="API ($ITREE_VERIFY_API_PATH)" version api pinned
  pinned="$(cfg_get INVENTREE_TAG)"
  verify_get "$ITREE_VERIFY_API_PATH" "$step"
  if [ "$verify_status" != 200 ]; then
    verify_fail "$step: HTTP $verify_status" "$(verify_status_hint "$verify_status")"
    return 0
  fi
  version="$(verify_json_string version)"
  api="$(verify_json_value apiVersion)"
  if [ "$(verify_json_string server)" != InvenTree ] || [ -z "$version" ] || [ -z "$api" ]; then
    verify_fail "$step: HTTP 200, but not the answer of InvenTree (no server, version or apiVersion)" \
      "Is another service published on $verify_addr:$site_port?"
    return 0
  fi
  if [ "$version" != "$pinned" ]; then
    verify_fail "$step: InvenTree $version, API version $api, but the pin is $pinned" \
      "A container of another pin is running. Run make up (it recreates the containers)."
    return 0
  fi
  verify_ok "$step: InvenTree $version (the pin), API version $api"
  if [ "$(verify_json_value worker_running)" = false ]; then
    warn "the API reports no running background worker. Check: make logs SERVICE=$ITREE_SVC_WORKER"
  fi
}

verify_web() {
  local step="Web UI ($ITREE_VERIFY_WEB_PATH)" asset result status size rc=0
  verify_get "$ITREE_VERIFY_WEB_PATH" "$step"
  if [ "$verify_status" != 200 ]; then
    verify_fail "$step: HTTP $verify_status" "$(verify_status_hint "$verify_status")"
    return 0
  fi
  asset="$(printf '%s' "$verify_body" | grep -oE "$ITREE_VERIFY_ASSET_PATTERN" | head -n 1 || true)"
  if [ -z "$asset" ]; then
    verify_fail "$step: the page names no web UI bundle (index-*.js)" \
      "$(verify_status_hint 200)"
    return 0
  fi
  result="$(verify_curl -o /dev/null -w '%{http_code} %{size_download}' "$site_scheme://$site_host:$site_port$asset")" || rc=$?
  if [ "$rc" -ne 0 ]; then
    verify_transport_error "$rc" "$step" "$verify_ca_arg"
  fi
  status="${result%% *}"
  size="${result##* }"
  if [ "$status" != 200 ] || [ "${size%%.*}" = 0 ]; then
    verify_fail "$step: $asset returned HTTP $status ($size bytes)" \
      "The static files are missing: the web UI shows INVE-E1. Run make up (it collects them again)."
    return 0
  fi
  verify_ok "$step: $asset (HTTP 200, $size bytes)"
}

# itree_verify DEV [CA_FILE]: run the checks; exits 1 when one of them fails.
# DEV=true checks the site URL that "up --dev" serves.
itree_verify() {
  local bind via mode=lenient
  if [ "$1" = true ]; then
    mode=dev
  fi
  verify_ca_arg="${2:-}"
  if ! command -v curl >/dev/null 2>&1; then
    err "ERROR: verify needs curl on this host; install curl. Nothing was checked."
    exit 1
  fi
  itree_render "$mode" || exit 1
  if ! parse_site_url "$(cfg_get INVENTREE_SITE_URL)"; then
    err "ERROR: INVENTREE_SITE_URL is not a valid site URL; run: make check"
    exit 1
  fi
  bind="$(cfg_get INVENTREE_BIND_ADDR)"
  verify_addr="$bind"
  if [ "$bind" = 0.0.0.0 ]; then
    verify_addr="$ITREE_LOOPBACK_ADDR"
  fi
  verify_curl_args=(--max-time "$ITREE_VERIFY_TIMEOUT" --proto "=$site_scheme"
    --connect-to "$site_host:$site_port:$verify_addr:$site_port")
  verify_ca=""
  if [ "$site_scheme" = http ]; then
    if [ -n "$verify_ca_arg" ]; then
      err "ERROR: CA_FILE applies to an https:// site URL only; $(cfg_get INVENTREE_SITE_URL) uses http://"
      exit 1
    fi
    via="plain HTTP, loopback only"
  else
    verify_ca="$verify_ca_arg"
    if [ -z "$verify_ca" ] && [ "$(cfg_get INVENTREE_PROXY_TLS)" = internal ]; then
      verify_ca="$ITREE_CA_EXPORT_FILE"
      if [ ! -f "$verify_ca" ]; then
        err "ERROR: no exported internal CA at $verify_ca; run: make export-ca (or pass CA_FILE=path). Nothing was checked."
        exit 1
      fi
    fi
    if [ -n "$verify_ca" ]; then
      if [ ! -r "$verify_ca" ]; then
        err "ERROR: cannot read the CA file $verify_ca. Nothing was checked."
        exit 1
      fi
      verify_curl_args+=(--cacert "$verify_ca")
      via="CA $verify_ca"
    else
      via="system trust store"
    fi
  fi
  log "Verifying $(cfg_get INVENTREE_SITE_URL) (connecting to $verify_addr:$site_port, $via)"
  verify_api
  verify_web
  if [ "$verify_failed" -gt 0 ]; then
    err "Verify failed: $verify_failed check(s) failed for $(cfg_get INVENTREE_SITE_URL)."
    exit 1
  fi
  log "Verify passed: the API and the web UI answer at $(cfg_get INVENTREE_SITE_URL)"
}
