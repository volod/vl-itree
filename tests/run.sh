#!/usr/bin/env bash

set -euo pipefail

# Garbage guard around the offline suites (make test). It runs each suite with
# a private TMPDIR and fails when a run leaves anything behind:
# - a file or directory in that TMPDIR (the suites' own temporary copies
#   included; they must remove them);
# - a Docker container, volume, network or image that did not exist before
#   the run. The suites may only call "docker compose version" and "docker
#   compose config", which create nothing (tests/lib.sh).
# Leftover temporary files are removed after they are reported; Docker
# objects are only reported, never removed.
#
# Usage: bash tests/run.sh [TEST_FILE...]   (default: every tests/test-*.sh)
# Run it while nothing else on the host creates Docker objects.

repo_root="$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd -P)"
if [ "$#" -gt 0 ]; then
  files=("$@")
else
  files=("$repo_root"/tests/test-*.sh)
fi

guard_tmp="$(mktemp -d "${TMPDIR:-/tmp}/vl-itree-tests.XXXXXX")"
trap 'rm -rf "$guard_tmp"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

# docker_state: one "<kind> <id>" line per Docker object, sorted; empty
# without a reachable Docker daemon.
docker_state() {
  command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1 || return 0
  {
    docker ps -aq --no-trunc | sed 's/^/container /'
    docker volume ls -q | sed 's/^/volume /'
    docker network ls -q --no-trunc | sed 's/^/network /'
    docker image ls -aq --no-trunc | sed 's/^/image /'
  } | sort -u
}

before="$(docker_state)"
failed=0
for t in "${files[@]}"; do
  echo "### $(basename "$t")"
  TMPDIR="$guard_tmp" bash "$t" || failed=1
  echo
done

echo "### garbage guard"
left="$(cd "$guard_tmp" && find . -mindepth 1 -maxdepth 1 | sed 's|^\./||' | sort)"
if [ -n "$left" ]; then
  printf 'FAIL  temporary files left behind (removed now): %s\n' "$(printf '%s' "$left" | tr '\n' ' ')"
  failed=1
else
  echo "PASS  no temporary files left behind"
fi
after="$(docker_state)"
created="$(comm -13 <(printf '%s\n' "$before") <(printf '%s\n' "$after") | sed '/^$/d')"
if [ -n "$created" ]; then
  echo "FAIL  Docker objects created during the tests (not removed; inspect them):"
  printf '%s\n' "$created" | sed 's/^/      /'
  failed=1
elif [ -z "$after" ]; then
  echo "SKIP  Docker objects (no Docker daemon reachable)"
else
  echo "PASS  no Docker container, volume, network or image created"
fi
exit "$failed"
