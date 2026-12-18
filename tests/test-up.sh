#!/usr/bin/env bash

set -euo pipefail

# Offline tests of the "up" sequence: the stack is started with --wait, then
# the static files are collected in the server container, and a failure of
# either step stops "up" with a non-zero exit. "check" starts nothing.
#
# These tests replace the harness shim (tests/lib.sh) with a recording stub
# that is used only here. The stub never runs the real docker: it answers
# "compose version", "image inspect" and "compose config" itself, records
# "compose up" and "compose exec" and answers them with the exit codes the
# test sets, answers "info" with the security options the test sets, and
# refuses everything else. No call can reach a container.
# Harness and safety rules: tests/lib.sh. Usage: make test

# shellcheck source=tests/lib.sh
. "$(dirname -- "$0")/lib.sh"

stub_bin="$work/bin-up"
stub_log="$work/up-calls.log"
mkdir -p "$stub_bin"
cat >"$stub_bin/docker" <<STUB
#!/usr/bin/env bash
printf '%s\n' "\$*" >>"$stub_log"
rc_of() { cat "$work/stub-\$1-rc" 2>/dev/null || echo 0; }
sub=
if [ "\${1:-}" = compose ]; then
  shift
  while [ "\$#" -gt 0 ]; do
    case "\$1" in
      --env-file | -f | --file | -p | --project-name | --project-directory | --profile)
        [ "\$#" -ge 2 ] || break
        shift 2 ;;
      -*) shift ;;
      *) sub="compose \$1"; break ;;
    esac
  done
elif [ "\${1:-}" = image ] && [ "\${2:-}" = inspect ]; then
  sub="image inspect"
elif [ "\${1:-}" = info ]; then
  sub="info"
fi
case "\$sub" in
  "compose version") echo "Docker Compose version v$ITREE_MIN_COMPOSE_VERSION"; exit 0 ;;
  "image inspect" | "compose config") exit 0 ;;
  "info")
    cat "$work/stub-info" 2>/dev/null || echo '["name=seccomp,profile=builtin","name=cgroupns"]'
    exit "\$(rc_of info)" ;;
  "compose up") exit "\$(rc_of up)" ;;
  "compose exec") echo "stub: exec \$*"; exit "\$(rc_of exec)" ;;
esac
echo "docker stub: refusing a docker call during tests" >&2
exit 99
STUB
chmod +x "$stub_bin/docker"

# run_up_stub ARGS...: run the copy's launcher with the recording stub; sets
# out, rc and calls (the compose subcommands, one per line)
run_up_stub() {
  rm -f "$stub_log" "$runtime_env"
  set +e
  out="$(env -i PATH="$stub_bin:$PATH" HOME="$HOME" bash "$copy/scripts/itree.sh" "$@" 2>&1)"
  rc=$?
  set -e
  calls="$(grep -E '^compose .* (up|exec) ' "$stub_log" 2>/dev/null | sed -E 's/^compose .* (up|exec) /\1 /' || true)"
}

# stub_rc STEP RC: exit code of the stub for "compose STEP" (up, exec)
stub_rc() {
  printf '%s\n' "$2" >"$work/stub-$1-rc"
}

want_up="up -d --remove-orphans --wait"
want_exec="exec -T --user $(id -u):$(id -g) $ITREE_SVC_SERVER invoke static --clear"

echo "== up: start, wait, collect static files =="
stub_rc up 0
stub_rc exec 0
write_local "INVENTREE_DB_PASSWORD=$dummy_pw"
run_up_stub up
if [ "$rc" -eq 0 ] && [ "$calls" = "$(printf '%s\n%s' "$want_up" "$want_exec")" ] \
  && printf '%s' "$out" | grep -q "Collecting static files in $ITREE_CT_SERVER" \
  && ! printf '%s' "$out" | grep -q "stub: exec" && no_secret_in_output; then
  ok "up runs '$want_up', then '$want_exec', in this order; the collection output stays hidden"
else
  ko "up sequence (exit $rc)"
  show "calls:" "$calls" "output:" "$out"
fi
if ! grep -vE '^compose version$|^image inspect |^info |^compose .* (up|exec) ' "$stub_log" >/dev/null; then
  ok "up makes no other docker call (with every pinned image present)"
else
  ko "unexpected docker calls:"
  show "$(cat "$stub_log")"
fi

run_up_stub up --dev
if [ "$rc" -eq 0 ] && [ "$calls" = "$(printf '%s\n%s' "$want_up" "$want_exec")" ]; then
  ok "up --dev collects the static files too"
else
  ko "up --dev (exit $rc)"
  show "calls:" "$calls" "output:" "$out"
fi

write_local "INVENTREE_DB_PASSWORD=$dummy_pw" "ITREE_INSTANCE=kn-test" \
  "INVENTREE_HTTP_PORT=28080" "INVENTREE_HTTPS_PORT=28443" "INVENTREE_SITE_URL=https://localhost:28443"
run_up_stub up
if [ "$rc" -eq 0 ] && [ "$calls" = "$(printf '%s\n%s' "$want_up" "$want_exec")" ] \
  && grep -q -- "--env-file $runtime_env .* exec " "$stub_log" \
  && grep -qx "COMPOSE_PROJECT_NAME='kn-test'" "$runtime_env" \
  && printf '%s' "$out" | grep -q "Collecting static files in kn-test-server"; then
  ok "a named instance collects in its own server (project kn-test, container kn-test-server)"
else
  ko "named instance (exit $rc)"
  show "calls:" "$calls" "output:" "$out"
fi

echo
echo "== up: failures are loud =="
stub_rc exec 1
run_up_stub up
if [ "$rc" -ne 0 ] && printf '%s' "$out" | grep -q "static file collection failed (step: invoke static in kn-test-server)" \
  && printf '%s' "$out" | grep -q "docker exec -u $(id -u):$(id -g) kn-test-server invoke static --clear" \
  && printf '%s' "$out" | grep -q "stub: exec" \
  && ! printf '%s' "$out" | grep -q "InvenTree is running" && no_secret_in_output; then
  ok "a failed collection stops up (exit $rc), shows its output, names the step and the retry command"
else
  ko "failed collection (exit $rc)"
  show "$out"
fi

stub_rc up 1
stub_rc exec 0
write_local "INVENTREE_DB_PASSWORD=$dummy_pw"
run_up_stub up
if [ "$rc" -ne 0 ] && [ "$calls" = "$want_up" ] \
  && printf '%s' "$out" | grep -q "did not become healthy (step: docker compose up --wait)" && no_secret_in_output; then
  ok "a stack that does not become healthy stops up before the collection (exit $rc)"
else
  ko "failed start (exit $rc)"
  show "calls:" "$calls" "output:" "$out"
fi

echo
echo "== Data of another owner is refused, never changed =="
# With ITREE_UID set to another id, every file of the copy's volume belongs to
# "someone else" without any root-owned fixture.
other_uid=$(($(id -u) + 4242))
write_local "INVENTREE_DB_PASSWORD=$dummy_pw" "ITREE_UID=$other_uid"
# rotate-db-password needs an existing database directory first.
mkdir -p "$copy_data/$ITREE_VOLUME_NAME/$ITREE_PGDATA_NAME"
: >"$copy_data/$ITREE_VOLUME_NAME/$ITREE_PGDATA_NAME/PG_VERSION"
for cmd in up db-up rotate-db-password; do
  run_up_stub "$cmd"
  if [ "$rc" -ne 0 ] && [ -z "$calls" ] \
    && printf '%s' "$out" | grep -q "holds files that do not belong to $other_uid:$(id -g)" \
    && printf '%s' "$out" | grep -q "sudo chown -R $other_uid:$(id -g) " \
    && printf '%s' "$out" | grep -q "Nothing was started" \
    && [ ! -e "$copy/.env.pending" ] \
    && ! grep -Eq '^compose .* (stop|run|rm|down) ' "$stub_log" && no_secret_in_output; then
    ok "$cmd refuses a volume of another owner before any start, and names both fixes"
  else
    ko "$cmd with foreign-owned data (exit $rc)"
    show "calls:" "$calls" "output:" "$out"
  fi
done
# A backup starts the database when it is not running (ensure_db_running in
# scripts/itree-backup.sh); it must refuse the same volume first.
rm -f "$stub_log"
set +e
out="$(env -i PATH="$stub_bin:$PATH" HOME="$HOME" bash "$copy/scripts/itree-backup.sh" 2>&1)"
rc=$?
set -e
if [ "$rc" -ne 0 ] && printf '%s' "$out" | grep -q "holds files that do not belong to $other_uid:$(id -g)" \
  && printf '%s' "$out" | grep -q "Nothing was started" \
  && ! grep -Eq '^compose .* (up|start|stop) ' "$stub_log" && no_secret_in_output; then
  ok "a backup that has to start the database refuses a volume of another owner before any start"
else
  ko "backup with foreign-owned data (exit $rc)"
  show "$out"
fi
rm -rf "${copy_data:?}/$ITREE_VOLUME_NAME/$ITREE_PGDATA_NAME"
write_local "INVENTREE_DB_PASSWORD=$dummy_pw"

echo
echo "== Docker daemons that remap ids are refused before anything is created =="
# The stub answers "docker info" with the security options measured on a
# rootless daemon and on one with userns-remap (record 0006).
fresh_data="$work/fresh-data"
write_local "INVENTREE_DB_PASSWORD=$dummy_pw" "ITREE_DATA_DIR=$fresh_data"
for mode in rootless userns-remap; do
  case "$mode" in
    rootless)
      printf '%s\n' '["name=seccomp,profile=builtin","name=rootless","name=cgroupns"]' >"$work/stub-info"
      why="PostgreSQL refuses to run as root"
      how="rootless" ;;
    userns-remap)
      printf '%s\n' '["name=apparmor,profile=default","name=seccomp,profile=builtin","name=userns","name=cgroupns"]' >"$work/stub-info"
      why="does not opt its containers out (userns_mode: host)"
      how="with userns-remap" ;;
  esac
  for cmd in up db-up check; do
    rm -rf "$fresh_data"
    run_up_stub "$cmd"
    if [ "$rc" -ne 0 ] && [ -z "$calls" ] \
      && printf '%s' "$out" | grep -q "the Docker daemon runs $how, which vl-itree does not support. Nothing was created or started." \
      && printf '%s' "$out" | grep -qF "$why" \
      && [ ! -e "$fresh_data/$ITREE_VOLUME_NAME" ] && ! grep -q '^image inspect ' "$stub_log" \
      && no_secret_in_output; then
      ok "$cmd refuses a daemon with $mode before creating the volume, pulling or starting anything"
    else
      ko "$cmd with $mode (exit $rc)"
      show "calls:" "$calls" "output:" "$out"
    fi
  done
done
# rotate-db-password and a backup that starts the database need an existing
# database directory.
mkdir -p "$fresh_data/$ITREE_VOLUME_NAME/$ITREE_PGDATA_NAME"
: >"$fresh_data/$ITREE_VOLUME_NAME/$ITREE_PGDATA_NAME/PG_VERSION"
run_up_stub rotate-db-password
if [ "$rc" -ne 0 ] && [ -z "$calls" ] && printf '%s' "$out" | grep -q "runs with userns-remap" \
  && [ ! -e "$copy/.env.pending" ]; then
  ok "rotate-db-password refuses a daemon with userns-remap before any change"
else
  ko "rotate-db-password with userns-remap (exit $rc)"
  show "calls:" "$calls" "output:" "$out"
fi
rm -f "$stub_log"
set +e
out="$(env -i PATH="$stub_bin:$PATH" HOME="$HOME" bash "$copy/scripts/itree-backup.sh" 2>&1)"
rc=$?
set -e
if [ "$rc" -ne 0 ] && printf '%s' "$out" | grep -q "runs with userns-remap" \
  && ! grep -Eq '^compose .* up ' "$stub_log"; then
  ok "a backup that has to start the database refuses a daemon with userns-remap"
else
  ko "backup with userns-remap (exit $rc)"
  show "$out"
fi
rm -rf "$fresh_data"
rm -f "$work/stub-info"

printf 'garbage\n' >"$work/stub-info"
stub_rc info 1
stub_rc up 0
stub_rc exec 0
write_local "INVENTREE_DB_PASSWORD=$dummy_pw"
run_up_stub up
if [ "$rc" -eq 0 ] && [ "$calls" = "$(printf '%s\n%s' "$want_up" "$want_exec")" ]; then
  ok "an unreadable docker info does not block up (the start reports its own errors)"
else
  ko "up with failing docker info (exit $rc)"
  show "calls:" "$calls" "output:" "$out"
fi
rm -f "$work/stub-info" "$work/stub-info-rc"

echo
echo "== check starts nothing =="
stub_rc up 0
run_up_stub check
if [ "$rc" -eq 0 ] && [ -z "$calls" ] && printf '%s' "$out" | grep -q 'nothing was started'; then
  ok "check makes no up or exec call"
else
  ko "check (exit $rc)"
  show "calls:" "$calls" "output:" "$out"
fi

echo
echo "== The stub of this suite =="
leaked=""
for call in "ps" "compose down" "compose -p x start" "run --rm x" "exec x invoke static" "compose"; do
  # shellcheck disable=SC2086  # each call is a word list on purpose
  if PATH="$stub_bin:$PATH" docker $call >/dev/null 2>&1; then
    leaked="$leaked [$call]"
  elif [ "$?" -ne 99 ]; then
    leaked="$leaked [$call: not refused]"
  fi
done
if [ -z "$leaked" ] && ! grep -q 'real_docker\|exec "' "$stub_bin/docker"; then
  ok "the recording stub never runs the real docker and refuses unknown calls"
else
  ko "the recording stub let calls through:$leaked"
fi

finish
