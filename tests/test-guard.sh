#!/usr/bin/env bash

set -euo pipefail

# Self-test of the garbage guard (tests/run.sh): a suite that leaves a
# temporary file fails the run and the file is removed; a clean suite passes
# and leaves nothing. Usage: make test

# shellcheck source=tests/lib.sh
. "$(dirname -- "$0")/lib.sh"

echo "== Garbage guard =="
system_tmp="$work/system-tmp"
mkdir -p "$system_tmp"
cat >"$work/test-leaky.sh" <<'SUITE'
mktemp "$TMPDIR/leaky-artifact.XXXXXX" >/dev/null
mkdir "$TMPDIR/leaky-dir"
SUITE
cat >"$work/test-clean.sh" <<'SUITE'
d="$(mktemp -d "$TMPDIR/clean.XXXXXX")"
rm -rf "$d"
SUITE

set +e
out="$(TMPDIR="$system_tmp" bash "$repo_root/tests/run.sh" "$work/test-leaky.sh" 2>&1)"
rc=$?
set -e
if [ "$rc" -ne 0 ] && printf '%s' "$out" | grep -q 'FAIL  temporary files left behind (removed now): leaky-artifact\.[^ ]* leaky-dir' \
  && [ -z "$(ls -A "$system_tmp")" ]; then
  ok "a suite that leaves temporary files fails the run, and the files are removed"
else
  ko "leaky suite (exit $rc, left: $(find "$system_tmp" -mindepth 1 | tr '\n' ' '))"
  show "$out"
fi

set +e
out="$(TMPDIR="$system_tmp" bash "$repo_root/tests/run.sh" "$work/test-clean.sh" 2>&1)"
rc=$?
set -e
if [ "$rc" -eq 0 ] && printf '%s' "$out" | grep -q 'PASS  no temporary files left behind' \
  && [ -z "$(ls -A "$system_tmp")" ]; then
  ok "a clean suite passes the guard and leaves nothing in the system temporary directory"
else
  ko "clean suite (exit $rc)"
  show "$out"
fi

finish
