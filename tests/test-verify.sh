#!/usr/bin/env bash

set -euo pipefail

# Offline tests of "verify": the read-only HTTP checks of a running instance
# over its site URL (scripts/lib/verify.sh).
#
# A recording "curl" stub, used only here, answers from files that each test
# writes: a status and a body per request path, or a curl exit code for every
# call. It never reaches the network and never runs the real curl. The docker
# shim of tests/lib.sh stays on PATH and records every call: verify makes
# none. Harness and safety rules: tests/lib.sh. Usage: make test

# shellcheck source=tests/lib.sh
. "$(dirname -- "$0")/lib.sh"

curl_bin="$work/bin-curl"
curl_dir="$work/curl"
curl_log="$work/curl-calls.log"
mkdir -p "$curl_bin" "$curl_dir"
cat >"$curl_bin/curl" <<STUB
#!/usr/bin/env bash
printf '%s\n' "\$*" >>"$curl_log"
rc="\$(cat "$curl_dir/rc" 2>/dev/null || echo 0)"
[ "\$rc" = 0 ] || exit "\$rc"
url="" out=""
while [ "\$#" -gt 0 ]; do
  case "\$1" in
    -o) out="\$2"; shift 2 ;;
    -w | --max-time | --proto | --connect-to | --cacert) shift 2 ;;
    http://* | https://*) url="\$1"; shift ;;
    *) shift ;;
  esac
done
rest="\${url#*://}"
key="\$(printf '/%s' "\${rest#*/}" | tr -c 'A-Za-z0-9' '_')"
status="\$(cat "$curl_dir/\$key.status" 2>/dev/null || echo 404)"
body="\$(cat "$curl_dir/\$key.body" 2>/dev/null || true)"
if [ "\$out" = /dev/null ]; then
  printf '%s %s' "\$status" "\${#body}"
else
  printf '%s\n%s' "\$body" "\$status"
fi
STUB
chmod +x "$curl_bin/curl"

# answer PATH STATUS [BODY]: the stub's answer to GET PATH
answer() {
  local key
  key="$(printf '%s' "$1" | tr -c 'A-Za-z0-9' '_')"
  printf '%s\n' "$2" >"$curl_dir/$key.status"
  printf '%s' "${3:-}" >"$curl_dir/$key.body"
}

# curl_rc RC: exit code of every curl call (0: answer from the files)
curl_rc() {
  printf '%s\n' "$1" >"$curl_dir/rc"
}

pin="$(kv_parse "$ITREE_VERSIONS_FILE" | kv_value INVENTREE_TAG)"
asset="/static/web/assets/index-Ab1_-z.js"
# The answer of InvenTree to GET /api/, shortened: plugins carry "version"
# keys of their own after the top-level one.
api_body() {
  printf '{"server": "InvenTree", "id": null, "version": "%s", "instance": "InvenTree", "apiVersion": 570, "worker_running": %s, "customize": {"logo": "/static/img/inventree.png", "login_message": null}, "active_plugins": [{"name": "A", "slug": "a", "version": "2.2.0"}, {"name": "B", "slug": "b", "version": "1.0.0"}], "settings": {"sso_enabled": false}}' \
    "${1:-$pin}" "${2:-true}"
}
web_body() {
  printf '<!DOCTYPE html>\n<html><body>\n<div id="spa_bundle"><script type="module" src="%s"></script><script type="module" src="/static/web/assets/DesktopAppView-x1.js"></script></div>\n</body></html>\n' "$1"
}
healthy() {
  curl_rc 0
  answer "$ITREE_VERIFY_API_PATH" 200 "$(api_body)"
  answer "$ITREE_VERIFY_WEB_PATH" 200 "$(web_body "$asset")"
  answer "$asset" 200 "export const app = 1;"
}

ca_file="$copy_data/$ITREE_CA_EXPORT_NAME"
export_ca() {
  mkdir -p "$copy_data"
  printf 'dummy CA certificate\n' >"$ca_file"
}

# run_verify ARGS...: run the copy's launcher with the curl stub first on PATH;
# sets out, rc and calls (the curl calls, one per line)
run_verify() {
  rm -f "$curl_log"
  run_verify_path "$curl_bin:$work/bin:$PATH" "$@"
}

run_verify_path() {
  local path="$1"
  shift
  reset_logs
  set +e
  out="$(env -i PATH="$path" HOME="$HOME" bash "$copy/scripts/itree.sh" "$@" 2>&1)"
  rc=$?
  set -e
  calls="$(cat "$curl_log" 2>/dev/null || true)"
}

no_docker_call() {
  [ ! -s "$work/docker-calls.log" ]
}

called() {
  printf '%s\n' "$calls" | grep -qF -- "$1"
}

echo "== verify: a healthy instance passes =="
write_local "INVENTREE_DB_PASSWORD=$dummy_pw"
export_ca
healthy
run_verify verify
if [ "$rc" -eq 0 ] && [ "$(printf '%s\n' "$calls" | wc -l)" -eq 3 ] \
  && printf '%s' "$out" | grep -q "OK    API ($ITREE_VERIFY_API_PATH): InvenTree $pin (the pin), API version 570" \
  && printf '%s' "$out" | grep -qF "OK    Web UI ($ITREE_VERIFY_WEB_PATH): $asset (HTTP 200," \
  && printf '%s' "$out" | grep -q "Verify passed" && no_docker_call && no_secret_in_output; then
  ok "verify reports the top-level version and API version (not a plugin's) and the bundle, exit 0"
else
  ko "healthy instance (exit $rc)"
  show "calls:" "$calls" "output:" "$out"
fi
if called "https://localhost:$def_https$ITREE_VERIFY_API_PATH" && called "https://localhost:$def_https$asset" \
  && ! printf '%s\n' "$calls" | grep -v '^-q ' >/dev/null \
  && [ "$(printf '%s\n' "$calls" | grep -cF -- "--connect-to localhost:$def_https:$ITREE_LOOPBACK_ADDR:$def_https")" -eq 3 ] \
  && [ "$(printf '%s\n' "$calls" | grep -cF -- "--cacert $ca_file")" -eq 3 ] \
  && [ "$(printf '%s\n' "$calls" | grep -cF -- "--proto =https")" -eq 3 ] \
  && [ "$(printf '%s\n' "$calls" | grep -cF -- "--max-time $ITREE_VERIFY_TIMEOUT")" -eq 3 ]; then
  ok "every request goes to the site URL over the published port, with the exported CA, https only, ~/.curlrc ignored (-q)"
else
  ko "curl arguments"
  show "$calls"
fi

answer "$ITREE_VERIFY_API_PATH" 200 "$(api_body "$pin" false)"
run_verify verify
if [ "$rc" -eq 0 ] && printf '%s' "$out" | grep -q "WARNING: the API reports no running background worker"; then
  ok "a stopped background worker is a warning, not a failure"
else
  ko "worker warning (exit $rc)"
  show "$out"
fi

echo
echo "== verify: each failure exits non-zero and says what to do =="
# expect_fail NAME PATTERN ARGS...: verify fails with PATTERN, makes no docker
# call and prints no secret.
expect_fail() {
  local name="$1" pattern="$2"
  shift 2
  run_verify "$@"
  if [ "$rc" -ne 0 ] && printf '%s' "$out" | grep -qF -- "$pattern" \
    && ! printf '%s' "$out" | grep -q "Verify passed" && no_docker_call && no_secret_in_output; then
    ok "$name (exit $rc: $(printf '%s\n' "$out" | grep -m1 -F -- "$pattern" | sed 's/^ *//'))"
  else
    ko "$name (exit $rc)"
    show "calls:" "$calls" "output:" "$out"
  fi
}

healthy
answer "$asset" 404 ""
expect_fail "a missing web UI bundle fails (static files not collected)" \
  "The static files are missing: the web UI shows INVE-E1. Run make up" verify
if printf '%s' "$out" | grep -q "OK    API" && printf '%s' "$out" | grep -q "1 check(s) failed"; then
  ok "the API is still reported when only the web UI fails"
else
  ko "API line with a failing web UI"
  show "$out"
fi

healthy
answer "$ITREE_VERIFY_API_PATH" 200 "$(api_body 0.17.0)"
expect_fail "a version other than the pin fails" "InvenTree 0.17.0, API version 570, but the pin is $pin" verify

healthy
answer "$ITREE_VERIFY_API_PATH" 502 ""
expect_fail "an API error fails and names the server logs" "make logs SERVICE=$ITREE_SVC_SERVER" verify
if printf '%s' "$out" | grep -q "OK    Web UI" && printf '%s\n' "$calls" | grep -qF -- "$asset"; then
  ok "the web UI is still checked when only the API fails"
else
  ko "web UI check with a failing API"
  show "$out"
fi

healthy
answer "$ITREE_VERIFY_API_PATH" 400 ""
expect_fail "a refused host name names the host settings" "check INVENTREE_SITE_URL and INVENTREE_ALLOWED_HOSTS" verify

healthy
answer "$ITREE_VERIFY_API_PATH" 200 '{"status": "ok"}'
expect_fail "an answer that is not InvenTree's fails" "not the answer of InvenTree" verify

healthy
answer "$ITREE_VERIFY_WEB_PATH" 200 "<html><body>maintenance</body></html>"
expect_fail "a page without the bundle fails" "the page names no web UI bundle" verify

healthy
curl_rc 7
expect_fail "a refused connection stops at the first request" "cannot connect to $ITREE_LOOPBACK_ADDR:$def_https" verify
if [ "$(printf '%s\n' "$calls" | wc -l)" -eq 1 ] && printf '%s' "$out" | grep -q "Is the stack running"; then
  ok "nothing else is requested after a transport failure"
else
  ko "transport failure stops verify"
  show "calls:" "$calls"
fi
curl_rc 60
expect_fail "a certificate that does not verify against the exported CA names make export-ca" \
  "export it again: make export-ca" verify
curl_rc 35
expect_fail "a failed TLS handshake points to verify-dev" "make verify-dev" verify
curl_rc 28
expect_fail "a timeout fails" "no answer within $ITREE_VERIFY_TIMEOUT s" verify

echo
echo "== verify: refusals before any request =="
healthy
rm -f "$ca_file"
expect_fail "internal TLS without an exported CA is refused" "run: make export-ca" verify
if [ -z "$calls" ]; then
  ok "no request is made without a CA"
else
  ko "requests without a CA"
  show "$calls"
fi
expect_fail "an unreadable CA_FILE is refused" "cannot read the CA file $work/none.crt" verify "$work/none.crt"

# A PATH with every command of this host except curl
nocurl_bin="$work/bin-nocurl"
mkdir -p "$nocurl_bin"
IFS=: read -r -a path_dirs <<<"$PATH"
for d in "${path_dirs[@]}"; do
  for f in "$d"/*; do
    name="${f##*/}"
    if [ "$name" != curl ] && [ -x "$f" ] && [ ! -e "$nocurl_bin/$name" ]; then
      ln -s "$f" "$nocurl_bin/$name"
    fi
  done
done
export_ca
run_verify_path "$work/bin:$nocurl_bin" verify
if [ "$rc" -ne 0 ] && printf '%s' "$out" | grep -q "verify needs curl on this host" && no_docker_call; then
  ok "verify without curl on the host is refused (exit $rc)"
else
  ko "no curl (exit $rc)"
  show "$out"
fi

echo
echo "== verify: site URL, bind address and trust =="
healthy
cust_ca="$work/custom-ca.crt"
printf 'dummy\n' >"$cust_ca"
rm -f "$curl_log"
reset_logs
set +e
out="$(env -i PATH="$curl_bin:$work/bin:$PATH" HOME="$HOME" make --no-print-directory -C "$copy" verify CA_FILE="$cust_ca" 2>&1)"
rc=$?
set -e
calls="$(cat "$curl_log" 2>/dev/null || true)"
if [ "$rc" -eq 0 ] && [ "$(printf '%s\n' "$calls" | grep -cF -- "--cacert $cust_ca")" -eq 3 ] \
  && ! called "--cacert $ca_file"; then
  ok "make verify CA_FILE=path trusts that CA instead of the exported one"
else
  ko "make verify CA_FILE (exit $rc)"
  show "calls:" "$calls" "output:" "$out"
fi

write_local "INVENTREE_DB_PASSWORD=$dummy_pw" "INVENTREE_BIND_ADDR=0.0.0.0" \
  "INVENTREE_SITE_URL=https://inventree.lan:$def_https"
run_verify verify
if [ "$rc" -eq 0 ] && called "https://inventree.lan:$def_https$ITREE_VERIFY_API_PATH" \
  && called "--connect-to inventree.lan:$def_https:$ITREE_LOOPBACK_ADDR:$def_https"; then
  ok "bind 0.0.0.0: the site host is checked over loopback, whatever it resolves to"
else
  ko "bind 0.0.0.0 (exit $rc)"
  show "calls:" "$calls" "output:" "$out"
fi

write_local "INVENTREE_DB_PASSWORD=$dummy_pw" "INVENTREE_BIND_ADDR=192.0.2.10" \
  "INVENTREE_SITE_URL=https://inventree.lan:$def_https"
run_verify verify
if [ "$rc" -eq 0 ] && called "--connect-to inventree.lan:$def_https:192.0.2.10:$def_https"; then
  ok "a LAN bind address is the address that is checked"
else
  ko "LAN bind (exit $rc)"
  show "calls:" "$calls" "output:" "$out"
fi

run_verify verify --dev
if [ "$rc" -eq 0 ] && called "http://localhost:$def_http$ITREE_VERIFY_API_PATH" \
  && called "--connect-to localhost:$def_http:$ITREE_LOOPBACK_ADDR:$def_http" \
  && called "--proto =http" && ! called "--cacert" && printf '%s' "$out" | grep -q "plain HTTP"; then
  ok "verify --dev checks the plain HTTP site URL that up --dev serves, with no CA"
else
  ko "verify --dev (exit $rc)"
  show "calls:" "$calls" "output:" "$out"
fi
expect_fail "CA_FILE with an http:// site URL is refused" "CA_FILE applies to an https:// site URL only" \
  verify --dev "$cust_ca"

printf 'dummy\n' >"$work/owner-cert.pem"
printf 'dummy\n' >"$work/owner-key.pem"
chmod 600 "$work/owner-key.pem"
write_local "INVENTREE_DB_PASSWORD=$dummy_pw" "INVENTREE_SITE_URL=https://inventree.lan:$def_https" \
  "INVENTREE_TLS_MODE=owner" "INVENTREE_TLS_CERT_FILE=$work/owner-cert.pem" \
  "INVENTREE_TLS_KEY_FILE=$work/owner-key.pem"
rm -f "$ca_file"
run_verify verify
if [ "$rc" -eq 0 ] && ! called "--cacert" && printf '%s' "$out" | grep -q "system trust store"; then
  ok "owner TLS uses the system trust store and needs no exported CA"
else
  ko "owner TLS (exit $rc)"
  show "calls:" "$calls" "output:" "$out"
fi
curl_rc 60
expect_fail "an owner certificate that does not verify suggests CA_FILE" "make verify CA_FILE=path" verify

echo
echo "== The stub of this suite =="
if ! grep -q 'exec \|/usr/bin/curl\|command -v curl' "$curl_bin/curl"; then
  ok "the curl stub answers from files and never runs the real curl"
else
  ko "the curl stub may reach the real curl"
fi

finish
