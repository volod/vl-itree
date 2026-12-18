#!/usr/bin/env bash

set -euo pipefail

# Offline tests of scripts/itree.sh: refused and accepted configurations.
# Harness and safety rules: tests/lib.sh. Usage: make test

# shellcheck source=tests/lib.sh
. "$(dirname -- "$0")/lib.sh"

# Owner TLS fixtures outside the copy
tls_dir="$work/owner-tls"
mkdir -p "$tls_dir"
have_openssl=false
if command -v openssl >/dev/null 2>&1; then
  have_openssl=true
  openssl req -x509 -newkey rsa:2048 -nodes -days 2 -subj /CN=inventree.lan \
    -addext subjectAltName=DNS:inventree.lan -keyout "$tls_dir/key.pem" \
    -out "$tls_dir/cert.pem" >/dev/null 2>&1
  chmod 600 "$tls_dir/key.pem"
fi

echo "== Refusals (launcher: up) =="
write_local
expect_refusal "no .env (default placeholder)" "is still a placeholder" up

write_local "INVENTREE_DB_PASSWORD=$ITREE_PLACEHOLDER"
expect_refusal "placeholder password" "INVENTREE_DB_PASSWORD is still a placeholder" up

write_local "INVENTREE_DB_PASSWORD=inventree"
expect_refusal "password 'inventree'" "INVENTREE_DB_PASSWORD equals a well-known default" up

write_local "INVENTREE_DB_PASSWORD=Short-dummy-15c"
expect_refusal "password shorter than $ITREE_MIN_SECRET_LENGTH characters" \
  "INVENTREE_DB_PASSWORD is shorter than $ITREE_MIN_SECRET_LENGTH characters" up

write_local "INVENTREE_DB_PASSWORD=$dummy_pw" "INVENTREE_BIND_ADDR=0.0.0.0" \
  "INVENTREE_SITE_URL=http://inventree.lan:$def_http"
expect_refusal "non-loopback bind with http:// site URL" "is not loopback but INVENTREE_SITE_URL uses http://" up

write_local "INVENTREE_DB_PASSWORD=$dummy_pw" "INVENTREE_BIND_ADDR=192.168.50.10" \
  "INVENTREE_SITE_URL=http://192.168.50.10:$def_http"
expect_refusal "LAN bind with http:// site URL" "is not loopback but INVENTREE_SITE_URL uses http://" up

write_local "INVENTREE_DB_PASSWORD=$dummy_pw"
LAUNCH_ENV=(INVENTREE_DB_PASSWORD=inventree)
expect_refusal "weak password from the environment overrides .env" "equals a well-known default" up
LAUNCH_ENV=()

write_local "INVENTREE_DB_PASSWORD=dummy\$with-dollar-sign"
expect_refusal "password with forbidden character" "contains a forbidden character" up

write_local "INVENTREE_DB_PASSWORD=$dummy_pw" "INVENTREE_ADMIN_USER=admin" \
  "INVENTREE_ADMIN_EMAIL=admin@example.invalid" "INVENTREE_ADMIN_PASSWORD=admin"
expect_refusal "weak admin password" "INVENTREE_ADMIN_PASSWORD equals a well-known default" up

write_local "INVENTREE_DB_PASSWORD=$dummy_pw" "INVENTREE_SITE_URL=https://localhost:443"
expect_refusal "site URL port differs from INVENTREE_HTTPS_PORT" "must equal INVENTREE_HTTPS_PORT" up

write_local "INVENTREE_DB_PASSWORD=$dummy_pw" "INVENTREE_SITE_URL=https://inventree.lan:$def_https/inventree"
expect_refusal "site URL with a path" "INVENTREE_SITE_URL must look like" up

write_local "INVENTREE_DB_PASSWORD=$dummy_pw" "INVENTREE_TLS_MODE=none"
expect_refusal "https:// site URL without a certificate mode" "INVENTREE_TLS_MODE must be" up

if [ "$have_openssl" = true ]; then
  mkdir -p "$copy/certs"
  cp "$tls_dir/cert.pem" "$tls_dir/key.pem" "$copy/certs/"
  chmod 600 "$copy/certs/key.pem"
  write_local "INVENTREE_DB_PASSWORD=$dummy_pw" "INVENTREE_SITE_URL=https://inventree.lan:$def_https" \
    "INVENTREE_TLS_MODE=owner" "INVENTREE_TLS_CERT_FILE=$copy/certs/cert.pem" \
    "INVENTREE_TLS_KEY_FILE=$copy/certs/key.pem"
  expect_refusal "owner certificate inside the repository" "must live outside the repository" up
  rm -rf "$copy/certs"

  write_local "INVENTREE_DB_PASSWORD=$dummy_pw" "INVENTREE_SITE_URL=https://other.lan:$def_https" \
    "INVENTREE_TLS_MODE=owner" "INVENTREE_TLS_CERT_FILE=$tls_dir/cert.pem" \
    "INVENTREE_TLS_KEY_FILE=$tls_dir/key.pem"
  expect_refusal "owner certificate for another host" "does not cover 'other.lan'" up
fi

write_local "INVENTREE_DB_PASSWORD=$dummy_pw" "ITREE_INSTANCE=Bad_Name"
expect_refusal "instance name with forbidden characters" "ITREE_INSTANCE must be empty" up

write_local "INVENTREE_DB_PASSWORD=$dummy_pw" "ITREE_INSTANCE=$ITREE_DEFAULT_PROJECT"
expect_refusal "instance named like the default project" "ITREE_INSTANCE must be empty" up

write_local "INVENTREE_DB_PASSWORD=$dummy_pw" "INVENTREE_DB_HOST_PORT=$def_https"
expect_refusal "database port equal to the HTTPS port" "INVENTREE_DB_HOST_PORT must differ" up

write_local "INVENTREE_DB_PASSWORD=$dummy_pw" "INVENTREE_DB_HOST_PORT=5432x"
expect_refusal "database port that is not a number" "INVENTREE_DB_HOST_PORT must be empty or a port number" up

write_local "INVENTREE_DB_PASSWORD=$dummy_pw" "ITREE_UID=0" "ITREE_GID=0"
expect_refusal "containers as root (ITREE_UID=0)" "ITREE_UID is 0 (root)" up

write_local "INVENTREE_DB_PASSWORD=$dummy_pw" "ITREE_GID=staff"
expect_refusal "a group id that is not a number" "ITREE_GID must be a numeric id" up

write_local "INVENTREE_DB_PASSWORD=$dummy_pw"
expect_refusal "unknown command does not start the stack" "Unknown command: upp" upp
expect_refusal "--dev with another command" "--dev is only valid with up, check or verify" down --dev

echo
echo "== Accepted configurations (launcher: check, docker compose config) =="
if [ "$have_compose" != true ]; then
  echo "SKIP  docker compose not available"
  finish
  exit $?
fi

# Default: loopback, internal CA, every value from docker/defaults.env
write_local "INVENTREE_DB_PASSWORD=$dummy_pw"
expect_ok "default config passes check; output contains no secret" check
perms="$(stat -c %a "$runtime_env" 2>/dev/null || stat -f %Lp "$runtime_env")"
if [ "$perms" = 600 ]; then ok "runtime env has mode 600"; else ko "runtime env mode is $perms"; fi
ports="$(compose_json | published_ports)"
show "$ports"
if [ "$(printf '%s\n' "$ports" | wc -l)" -eq 2 ] \
  && printf '%s\n' "$ports" | grep -q "^$ITREE_SVC_PROXY $ITREE_LOOPBACK_ADDR:$def_http->$def_http\$" \
  && printf '%s\n' "$ports" | grep -q "^$ITREE_SVC_PROXY $def_bind:$def_https->$def_https\$"; then
  ok "default publishes only the proxy, on $def_bind:$def_https and $ITREE_LOOPBACK_ADDR:$def_http"
else
  ko "default published ports"
fi
name="$(compose_json | project_name)"
if [ "$name" = "$ITREE_DEFAULT_PROJECT" ]; then ok "compose project name stays '$name'"; else ko "compose project name is '$name'"; fi
containers="$(compose_json | container_names)"
if [ "$containers" = "$ITREE_SVC_CACHE $ITREE_SVC_DB $ITREE_SVC_PROXY $ITREE_SVC_SERVER $ITREE_SVC_WORKER" ]; then
  ok "default instance keeps the container names ($containers)"
else
  ko "default container names: $containers"
fi
for kv in "INVENTREE_DB_HOST='$ITREE_SVC_DB'" "INVENTREE_DB_PORT='$ITREE_DB_CONTAINER_PORT'" \
  "INVENTREE_CACHE_HOST='$ITREE_SVC_CACHE'" "INVENTREE_CACHE_PORT='$ITREE_CACHE_CONTAINER_PORT'"; do
  if grep -qx "$kv" "$runtime_env"; then ok "runtime env sets computed $kv"; else ko "runtime env lacks $kv"; fi
done
if ! grep -Eq "^(INVENTREE_ADMIN_USER|ITREE_INSTANCE|INVENTREE_DB_HOST_PORT)=" "$runtime_env"; then
  ok "empty settings are left out of the runtime env"
else
  ko "empty settings reached the runtime env"
fi
server_env="$(compose_json | service_env "$ITREE_SVC_SERVER")"
case " $server_env " in
  *" INVENTREE_SITE_URL "*" ITREE_RUNTIME_ENV_FILE "*) ok "server reads the runtime env as env_file" ;;
  *) ko "server environment: $server_env" ;;
esac

# Data ownership: every container runs as the user who runs make, so the
# whole data volume belongs to that user. Server and worker start as root only
# to open /root and drop to the same ids with setpriv.
owner="$(id -u):$(id -g)"
users="$(compose_json | python3 -I -c '
import json, sys
for name, svc in sorted(json.load(sys.stdin)["services"].items()):
    entry = " ".join(svc.get("entrypoint") or [])
    print(name, svc.get("user", "-"), "drop" if "setpriv --reuid=" in entry else "-")
')"
show "$users"
want_users="$(printf '%s %s -\n' "$ITREE_SVC_CACHE" "$owner" "$ITREE_SVC_DB" "$owner" "$ITREE_SVC_PROXY" "$owner")"
if grep -qx "ITREE_UID='$(id -u)'" "$runtime_env" && grep -qx "ITREE_GID='$(id -g)'" "$runtime_env" \
  && [ "$(printf '%s\n' "$users" | grep -v "^inventree-\(server\|worker\) - drop$")" = "$want_users" ] \
  && [ "$(compose_json | grep -o "setpriv --reuid=$(id -u) --regid=$(id -g) " | wc -l)" -eq 2 ]; then
  ok "every container runs as $owner (server and worker drop to it from root)"
else
  ko "container users (runtime env: $(grep '^ITREE_[UG]ID=' "$runtime_env" | tr '\n' ' '))"
fi
# No container gains privileges after it starts: a setuid-root binary of an image (su, mount,
# ...) or a file capability grants the container user nothing (record 0010). The overlays
# must not change the option.
nnp_missing="$(compose_json | python3 -I -c '
import json, sys
for name, svc in sorted(json.load(sys.stdin)["services"].items()):
    if "no-new-privileges:true" not in (svc.get("security_opt") or []):
        print(name)
' | tr '\n' ' ')"
nnp_overlay="$(grep -l 'security_opt' "$copy"/docker/docker-compose.*.yml 2>/dev/null || true)"
if [ -z "$nnp_missing$nnp_overlay" ]; then
  ok "every container runs with no-new-privileges (no overlay changes it)"
else
  ko "no-new-privileges missing for: ${nnp_missing:-none}; overlays that set security_opt: ${nnp_overlay:-none}"
fi
# The server repeats the image command (an entrypoint override clears it); a
# pin change must not leave it behind. Read-only "docker image inspect".
cmd_check="$(compose_json | python3 -I -c '
import json, subprocess, sys
svc = json.load(sys.stdin)["services"][sys.argv[2]]
found = subprocess.run([sys.argv[1], "image", "inspect", "-f", "{{json .Config.Cmd}}", svc["image"]],
                       capture_output=True, text=True, check=False)
if found.returncode != 0:
    print("missing")
else:
    norm = lambda c: [part.replace("$$", "$") for part in c]
    print("same" if norm(svc["command"]) == norm(json.loads(found.stdout)) else "differs: %s" % found.stdout.strip())
' "$real_docker" "$ITREE_SVC_SERVER")"
case "$cmd_check" in
  same) ok "the server command in docker-compose.yml equals the pinned image command" ;;
  missing) echo "SKIP  server command check; the pinned InvenTree image is not in the local store" ;;
  *) ko "the server command no longer matches the pinned image: $cmd_check" ;;
esac
write_local "INVENTREE_DB_PASSWORD=$dummy_pw" "ITREE_UID=4321" "ITREE_GID=4322"
run_launcher check
if [ "$rc" -eq 0 ] && [ "$(compose_json | grep -c '4321:4322\|--reuid=4321 --regid=4322')" -eq 5 ]; then
  ok "ITREE_UID and ITREE_GID in .env choose the ids of all five containers"
else
  ko "explicit ITREE_UID/ITREE_GID (exit $rc)"
  show "$out"
fi
write_local "INVENTREE_DB_PASSWORD=$dummy_pw"
run_launcher check

# A missing data directory (an unmounted disk) stops the stack instead of
# starting it empty somewhere else.
creatable="$(compose_json | creatable_mounts)"
if [ -z "$creatable" ]; then
  ok "every mount is a bind mount that Docker never creates (create_host_path: false)"
else
  ko "mounts whose missing source Docker would create:"
  show "$creatable"
fi
# The same verdicts whichever way Compose writes create_host_path (record 0012).
bind_sample() {
  printf '{"services": {"s": {"volumes": [{"type": "bind", "target": "/f", "bind": %s},
    {"type": "bind", "target": "/t", "bind": %s}, {"type": "bind", "target": "/u"},
    {"type": "volume", "target": "/v"}]}}}' "$1" "$2"
}
v5='{"false": {"create_host_path": false}, "true": {}}'
older='{"false": {}, "true": {"create_host_path": true}}'
want="$(printf 's %s\n' /t /u /v)"
if [ "$(bind_sample '{"create_host_path": false}' '{}' | creatable_mounts "$v5")" = "$want" ] \
  && [ "$(bind_sample '{}' '{"create_host_path": true}' | creatable_mounts "$older")" = "$want" ] \
  && bind_sample '{}' '{}' | creatable_mounts '{"false": {}, "true": {}}' | grep -q '^- ' \
  && printf '' | creatable_mounts "$v5" | grep -q '^- '; then
  ok "the mount check reads create_host_path as Compose v5 and older releases write it, and fails when it cannot"
else
  ko "the mount check misreads one way Compose writes create_host_path"
fi

# Garbage: an image VOLUME without a mount leaves an anonymous volume per start.
volumes="$(compose_json | uncovered_image_volumes)"
uncovered="$(printf '%s\n' "$volumes" | grep -v ' -$' | sed '/^$/d' || true)"
missing="$(printf '%s\n' "$volumes" | grep ' -$' | cut -d' ' -f1 | tr '\n' ' ' || true)"
if [ -n "$uncovered" ]; then
  ko "image volumes without a mount (every start would leave an anonymous volume):"
  show "$uncovered"
elif [ -n "$missing" ]; then
  echo "SKIP  image volume check; images not in the local store for: $missing"
else
  ok "every VOLUME of every pinned image is a mount target (no anonymous volumes)"
fi

# Optional PostgreSQL port: loopback only, beside the proxy
write_local "INVENTREE_DB_PASSWORD=$dummy_pw" "INVENTREE_DB_HOST_PORT=15433"
run_launcher check
ports="$(compose_json | published_ports)"
show "$ports"
if [ "$rc" -eq 0 ] && [ "$(printf '%s\n' "$ports" | wc -l)" -eq 3 ] \
  && printf '%s\n' "$ports" | grep -q "^$ITREE_SVC_DB $ITREE_LOOPBACK_ADDR:15433->$ITREE_DB_CONTAINER_PORT\$" \
  && printf '%s' "$out" | grep -q "PostgreSQL:  $ITREE_LOOPBACK_ADDR:15433"; then
  ok "INVENTREE_DB_HOST_PORT publishes PostgreSQL on $ITREE_LOOPBACK_ADDR only"
else
  ko "database port (exit $rc)"
  show "$out"
fi

# A named instance: own project and container names, same services
write_local "INVENTREE_DB_PASSWORD=$dummy_pw" "ITREE_INSTANCE=kn-test" \
  "INVENTREE_HTTP_PORT=28080" "INVENTREE_HTTPS_PORT=28443" \
  "INVENTREE_SITE_URL=https://localhost:28443"
run_launcher check
name="$(compose_json | project_name)"
containers="$(compose_json | container_names)"
if [ "$rc" -eq 0 ] && [ "$name" = kn-test ] \
  && [ "$containers" = "kn-test-cache kn-test-db kn-test-proxy kn-test-server kn-test-worker" ] \
  && grep -qx "ITREE_CT_SERVER='kn-test-server'" "$runtime_env"; then
  ok "ITREE_INSTANCE=kn-test sets project kn-test and containers $containers"
else
  ko "named instance (exit $rc, project '$name', containers '$containers')"
  show "$out"
fi
proxy_env="$(compose_json | service_env "$ITREE_SVC_PROXY")"
cache_env="$(compose_json | service_env "$ITREE_SVC_CACHE")"
case "$proxy_env $cache_env" in
  *PASSWORD*) ko "proxy or cache receives a password variable" ;;
  *) ok "proxy and cache receive no credentials (proxy env: $proxy_env)" ;;
esac
images="$(compose_json | python3 -I -c 'import json,sys; [print(s["image"]) for s in json.load(sys.stdin)["services"].values()]' | sort -u)"
show "$images"
if ! printf '%s\n' "$images" | grep -vq '@sha256:[0-9a-f]\{64\}$'; then
  ok "every image is pinned by tag and digest"
else
  ko "unpinned image found"
fi

# LAN exposure over HTTPS with the internal CA
write_local "INVENTREE_DB_PASSWORD=$dummy_pw" "INVENTREE_BIND_ADDR=192.168.50.10" \
  "INVENTREE_SITE_URL=https://inventree.lan:$def_https"
run_launcher check
ports="$(compose_json | published_ports)"
if [ "$rc" -eq 0 ] && printf '%s\n' "$ports" | grep -q "^$ITREE_SVC_PROXY 192.168.50.10:$def_https->$def_https\$" \
  && printf '%s\n' "$ports" | grep -q "^$ITREE_SVC_PROXY $ITREE_LOOPBACK_ADDR:$def_http->$def_http\$" \
  && [ "$(printf '%s\n' "$ports" | wc -l)" -eq 2 ]; then
  ok "LAN + https: HTTPS on 192.168.50.10:$def_https, HTTP stays on $ITREE_LOOPBACK_ADDR"
else
  ko "LAN + https (exit $rc)"
  show "$out" "$ports"
fi
for kv in "INVENTREE_ALLOWED_HOSTS='inventree.lan,$ITREE_LOOPBACK_ADDR'" \
  "INVENTREE_TRUSTED_ORIGINS='https://inventree.lan:$def_https'" \
  "INVENTREE_SESSION_COOKIE_SECURE='True'" "INVENTREE_PROXY_TLS='internal'"; do
  if grep -qx "$kv" "$runtime_env"; then ok "runtime env sets $kv"; else ko "runtime env lacks $kv"; fi
done

# A stray exported variable cannot change the validated bind address
write_local "INVENTREE_DB_PASSWORD=$dummy_pw"
LAUNCH_ENV=(INVENTREE_BIND_ADDR=0.0.0.0 "INVENTREE_SITE_URL=http://inventree.lan:$def_http")
run_launcher check
LAUNCH_ENV=()
if [ "$rc" -eq 0 ] && ! printf '%s\n' "$out" | grep -q '0.0.0.0' \
  && ! grep -q 'INVENTREE_BIND_ADDR=0.0.0.0' "$work/docker-env.log"; then
  ok "exported INVENTREE_BIND_ADDR/SITE_URL are ignored and unset for compose ($(sort -u "$work/docker-env.log" | tr '\n' ' '))"
else
  ko "exported variables leaked into the configuration"
fi

# --dev forces loopback even when .env asks for 0.0.0.0
write_local "INVENTREE_DB_PASSWORD=$ITREE_PLACEHOLDER" "INVENTREE_BIND_ADDR=0.0.0.0" \
  "INVENTREE_SITE_URL=https://inventree.lan:$def_https"
run_launcher check --dev
ports="$(compose_json | published_ports)"
show "$(printf '%s\n' "$out" | grep -E 'WARNING|Site URL|bind')" "$ports"
if [ "$rc" -eq 0 ] && printf '%s' "$out" | grep -q 'DEVELOPMENT MODE' \
  && ! printf '%s\n' "$ports" | grep -vq " ${ITREE_LOOPBACK_ADDR//./\\.}:"; then
  ok "--dev binds every published port to $ITREE_LOOPBACK_ADDR and prints a warning"
else
  ko "--dev binding (exit $rc)"
fi
if grep -qx "INVENTREE_SITE_URL='http://localhost:$def_http'" "$runtime_env"; then
  ok "--dev replaces a non-loopback site URL with http://localhost:$def_http"
else
  ko "--dev site URL"
fi

if [ "$have_openssl" = true ]; then
  write_local "INVENTREE_DB_PASSWORD=$dummy_pw" "INVENTREE_BIND_ADDR=0.0.0.0" \
    "INVENTREE_SITE_URL=https://inventree.lan:$def_https" "INVENTREE_TLS_MODE=owner" \
    "INVENTREE_TLS_CERT_FILE=$tls_dir/cert.pem" "INVENTREE_TLS_KEY_FILE=$tls_dir/key.pem"
  run_launcher check
  mounts="$(compose_json | python3 -I -c '
import json, sys
for v in json.load(sys.stdin)["services"][sys.argv[1]]["volumes"]:
    if v["target"].startswith("/etc/caddy/tls/"):
        print(v["source"], "->", v["target"], "read_only=%s" % v.get("read_only", False))
' "$ITREE_SVC_PROXY")"
  show "$mounts"
  if [ "$rc" -eq 0 ] && [ "$(printf '%s\n' "$mounts" | grep -c 'read_only=True')" -eq 2 ] \
    && [ -z "$(compose_json | creatable_mounts)" ]; then
    ok "owner TLS mode mounts certificate and key read-only from outside the repository"
  else
    ko "owner TLS mode (exit $rc)"
    show "$out"
  fi
fi

finish
