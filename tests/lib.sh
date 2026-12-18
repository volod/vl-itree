# shellcheck shell=bash
# shellcheck disable=SC2034  # variables are used by the test files that source this one
#
# Shared harness of the offline tests. Nothing here starts, stops or pulls a
# container, and nothing touches .env or the data directory of the real
# checkout:
# - the tracked files are copied into a throwaway directory;
# - a "docker" shim on PATH passes only "docker compose version" and
#   "docker compose ... config" to the real docker, answers "docker info"
#   itself and fails on anything else, so a refused start provably never
#   reached Docker;
# - all passwords are dummy values generated per run;
# - expected defaults are read from docker/defaults.env, never repeated here.
#
# Source it from a tests/test-*.sh file, then call finish at the end.

repo_root="$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)"
# Constants and the KEY=VALUE helpers of the scripts under test.
project_root="$repo_root"
# shellcheck source=scripts/lib/common.sh
. "$repo_root/scripts/lib/common.sh"
work="$(mktemp -d "${TMPDIR:-/tmp}/vl-itree-test.XXXXXX")"
# The throwaway copy goes away on every exit, also on Ctrl-C or kill (tests/run.sh
# fails the run if anything is left).
trap 'rm -rf "$work"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

pass=0
fail=0
ok() { pass=$((pass + 1)); printf 'PASS  %s\n' "$*"; }
ko() { fail=$((fail + 1)); printf 'FAIL  %s\n' "$*"; }
show() { printf '%s\n' "$@" | sed 's/^/      /'; }

finish() {
  echo
  printf 'Result: %d passed, %d failed\n' "$pass" "$fail"
  [ "$fail" -eq 0 ]
}

# default KEY: the value of KEY in docker/defaults.env.
default() {
  kv_parse "$ITREE_DEFAULTS_FILE" | kv_value "$1"
}
def_http="$(default INVENTREE_HTTP_PORT)"
def_https="$(default INVENTREE_HTTPS_PORT)"
def_bind="$(default INVENTREE_BIND_ADDR)"
def_data="$(default ITREE_DATA_DIR)"

real_docker="$(command -v docker || true)"
have_compose=false
if [ -n "$real_docker" ] && "$real_docker" compose version >/dev/null 2>&1; then
  have_compose=true
fi

# Throwaway copy of the tracked deployment files (no data, no secrets)
copy="$work/vl-itree"
mkdir -p "$copy"
cp -R "$repo_root/Makefile" "$repo_root/make" "$repo_root/scripts" "$repo_root/docker" \
  "$repo_root/.env.example" "$copy/"
copy_data="$copy/$def_data"
runtime_env="$copy_data/$ITREE_RUNTIME_ENV_NAME"

# docker shim
mkdir -p "$work/bin"
cat >"$work/bin/docker" <<SHIM
#!/usr/bin/env bash
printf '%s\n' "\$*" >>"$work/docker-calls.log"
# The compose subcommand is the first argument after the global options and
# their values. Only "version" and "config" (read-only) reach Docker: the copy
# uses the default project and container names, so anything else could act on
# a real stack of this host. "info" is answered here and never reaches Docker:
# the security options of a plain rootful daemon, or what a test wrote to
# docker-info (scripts/lib/ownership.sh reads them).
if [ "\${1:-}" = info ]; then
  cat "$work/docker-info" 2>/dev/null || echo '["name=seccomp,profile=builtin","name=cgroupns"]'
  exit 0
fi
sub=
orig=("\$@")
if [ "\${1:-}" = compose ]; then
  shift
  while [ "\$#" -gt 0 ]; do
    case "\$1" in
      --env-file | -f | --file | -p | --project-name | --project-directory | --profile)
        [ "\$#" -ge 2 ] || break
        shift 2 ;;
      -*) shift ;;
      *) sub="\$1"; break ;;
    esac
  done
fi
case "\$sub" in
  version)
    exec "$real_docker" compose version ;;
  config)
    # Record what compose interpolation sees for a non-secret key
    printf 'ENV INVENTREE_BIND_ADDR=%s\n' "\${INVENTREE_BIND_ADDR-<unset>}" >>"$work/docker-env.log"
    exec "$real_docker" "\${orig[@]}" ;;
esac
echo "docker shim: refusing a docker call during tests" >&2
exit 99
SHIM
chmod +x "$work/bin/docker"

# Dummy, non-default secrets for this run only
dummy_pw="dummy-$(od -An -N12 -tx1 /dev/urandom | tr -d ' \n')"
dummy_admin_pw="dummyadmin-$(od -An -N12 -tx1 /dev/urandom | tr -d ' \n')"

# write_local LINE...: replace .env in the copy (no argument: remove it)
write_local() {
  rm -f "$copy/.env"
  if [ "$#" -gt 0 ]; then
    printf '%s\n' "$@" >"$copy/.env"
    chmod 600 "$copy/.env"
  fi
}

reset_logs() {
  rm -f "$runtime_env" "$work/docker-calls.log" "$work/docker-env.log"
}

# run_launcher ARGS...: run the copy's launcher with a clean environment plus
# extra NAME=VALUE pairs from LAUNCH_ENV; sets out, rc
LAUNCH_ENV=()
run_launcher() {
  reset_logs
  set +e
  out="$(env -i PATH="$work/bin:$PATH" HOME="$HOME" ${LAUNCH_ENV[@]+"${LAUNCH_ENV[@]}"} \
    bash "$copy/scripts/itree.sh" "$@" 2>&1)"
  rc=$?
  set -e
}

# run_make TARGET...: run make in the copy with a clean environment; sets out, rc
run_make() {
  reset_logs
  set +e
  out="$(env -i PATH="$work/bin:$PATH" HOME="$HOME" make --no-print-directory -C "$copy" "$@" 2>&1)"
  rc=$?
  set -e
}

no_secret_in_output() {
  case "$out" in
    *"$dummy_pw"* | *"$dummy_admin_pw"*) return 1 ;;
  esac
  return 0
}

only_safe_docker_calls() {
  [ ! -f "$work/docker-calls.log" ] && return 0
  ! grep -Ev '^compose version|(^| )config( |$)|^info ' "$work/docker-calls.log" >/dev/null
}

# expect_refusal NAME PATTERN ARGS...: the launcher fails with PATTERN, writes
# no runtime env, calls no unsafe docker command and prints no secret.
expect_refusal() {
  local name="$1" pattern="$2"
  shift 2
  run_launcher "$@"
  if [ "$rc" -ne 0 ] && printf '%s' "$out" | grep -q -- "$pattern" \
    && [ ! -f "$runtime_env" ] && only_safe_docker_calls && no_secret_in_output; then
    ok "$name (exit $rc: $(printf '%s\n' "$out" | grep -m1 -- "$pattern"))"
  else
    ko "$name (exit $rc)"
    show "$out"
  fi
}

# expect_ok NAME ARGS...: the launcher succeeds, calls no unsafe docker
# command and prints no secret.
expect_ok() {
  local name="$1"
  shift
  run_launcher "$@"
  if [ "$rc" -eq 0 ] && only_safe_docker_calls && no_secret_in_output; then
    ok "$name"
  else
    ko "$name (exit $rc)"
    show "$out"
  fi
}

# compose_json: resolved compose config of the copy's runtime env, as JSON
compose_json() {
  compose_json_for "$runtime_env"
}

# compose_json_for ENV_FILE: resolved compose config for a runtime env
compose_json_for() {
  local env_file="$1" files=(-f "$copy/docker/docker-compose.yml")
  if grep -q "^INVENTREE_PROXY_TLS='owner'" "$env_file"; then
    files+=(-f "$copy/docker/docker-compose.tls-owner.yml")
  fi
  if grep -q "^INVENTREE_DB_HOST_PORT='[0-9]" "$env_file"; then
    files+=(-f "$copy/docker/docker-compose.db-port.yml")
  fi
  env -i PATH="$PATH" HOME="$HOME" "$real_docker" compose --env-file "$env_file" \
    "${files[@]}" config --format json
}

# Filters of compose_json output
project_name() {
  python3 -I -c 'import json, sys; print(json.load(sys.stdin)["name"])'
}

container_names() {
  python3 -I -c '
import json, sys
print(" ".join(sorted(s["container_name"] for s in json.load(sys.stdin)["services"].values())))
'
}

published_ports() {
  # print "service host_ip:published->target" for each published port
  python3 -I -c '
import json, sys
cfg = json.load(sys.stdin)
for name, svc in sorted(cfg["services"].items()):
    for p in svc.get("ports", []):
        print("%s %s:%s->%s" % (name, p.get("host_ip", "*"), p.get("published"), p.get("target")))
'
}

# service_env SERVICE: sorted environment variable names of SERVICE
service_env() {
  python3 -I -c '
import json, sys
svc = json.load(sys.stdin)["services"][sys.argv[1]]
print(" ".join(sorted(svc.get("environment") or {})))
' "$1"
}

# uncovered_image_volumes: read compose_json output; print "service path" for
# each VOLUME a service's image declares that is not exactly the target of a
# mount of that service. Docker creates an anonymous volume for such a path
# on every container start, and nothing removes it. A service whose image is
# not in the local store prints "service -". Uses only "docker image inspect".
uncovered_image_volumes() {
  python3 -I -c '
import json, subprocess, sys
for name, svc in sorted(json.load(sys.stdin)["services"].items()):
    found = subprocess.run(
        [sys.argv[1], "image", "inspect", "-f", "{{json .Config.Volumes}}", svc["image"]],
        capture_output=True, text=True, check=False,
    )
    if found.returncode != 0:
        print(name, "-")
        continue
    declared = json.loads(found.stdout) or {}
    targets = {v["target"].rstrip("/") for v in svc.get("volumes", [])}
    targets |= {t.split(":")[0].rstrip("/") for t in svc.get("tmpfs", [])}
    for path in sorted(declared):
        if path.rstrip("/") not in targets:
            print(name, path)
' "$real_docker"
}

# bind_renderings: how this Compose writes the "bind" field of a bind mount
# with create_host_path false and true in "config --format json", as
# {"false": ..., "true": ...}. Compose v5 writes false and leaves true out;
# older releases leave false out, so an empty bind field means opposite things
# (record 0012). Read once per run.
bind_renderings() {
  local dir="$work/bind-probe"
  if [ ! -s "$dir/renderings.json" ]; then
    mkdir -p "$dir/f" "$dir/t"
    cat >"$dir/compose.yml" <<'YAML'
services:
  probe:
    image: probe
    volumes:
      - {type: bind, source: ./f, target: /f, bind: {create_host_path: false}}
      - {type: bind, source: ./t, target: /t, bind: {create_host_path: true}}
YAML
    env -i PATH="$PATH" HOME="$HOME" "$real_docker" compose -f "$dir/compose.yml" \
      config --format json | python3 -I -c '
import json, sys
vols = {v["target"]: v.get("bind") for v in json.load(sys.stdin)["services"]["probe"]["volumes"]}
print(json.dumps({"false": vols["/f"], "true": vols["/t"]}))
' >"$dir/renderings.json" || rm -f "$dir/renderings.json"
  fi
  cat "$dir/renderings.json" 2>/dev/null || true
}

# creatable_mounts [RENDERINGS]: read compose_json output; print "service
# target" for each mount that is not a bind mount with create_host_path false,
# read as RENDERINGS says (default: bind_renderings). Docker creates a missing
# source of such a mount, also when it restarts the container on boot before
# the disk with the data directory is mounted: the database would then start
# empty on the wrong disk. The output follows from the value Compose read, so
# a mount written like false behaves like false. Prints a "-" line when it
# cannot decide.
creatable_mounts() {
  python3 -I -c '
import json, sys
def chp(bind):
    return None if bind is None else {k: v for k, v in bind.items() if k == "create_host_path"}
try:
    r = json.loads(sys.argv[1])
    false, true = chp(r["false"]), chp(r["true"])
    cfg = json.load(sys.stdin)
except (ValueError, KeyError, AttributeError):
    sys.exit(print("- cannot read the compose config or how Compose writes create_host_path"))
if false == true:
    sys.exit(print("- this Compose writes create_host_path false like true: %s" % sys.argv[1]))
for name, svc in sorted(cfg["services"].items()):
    for v in svc.get("volumes", []):
        if v.get("type") != "bind" or chp(v.get("bind")) != false:
            print(name, v["target"])
' "${1:-$(bind_renderings)}"
}
