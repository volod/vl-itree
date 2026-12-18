# 0001 adhoc collect-static-files

Status: accepted (ships in 2.1.0; release: [record 0011](0011-upgrade-path-release-v2-1-0.md))

## Work contract

Direct request: a fresh instance shows INVE-E1 because static files are never collected. Target
vl-itree 2.0.1 (later folded into 2.1.0 by the owner; see record 0004) (InvenTree 1.7.6, API 570, same pins). `make up` must collect static files on a
fresh data directory, refresh them after a pin change, repair a 2.0.0 instance in one run without
touching data, secret key, CA or tokens, work for named instances, and fail loudly. `check` still
starts nothing.

## Implementation and decisions

- `up` runs `docker compose up -d --remove-orphans --wait`, then
  `docker compose exec -T inventree-server invoke static --clear` in the instance's project
  (with `--user ITREE_UID:ITREE_GID` since record 0003).
- No image setting collects core static files at start (1.7.6 `init.sh`, `tasks.py`, settings);
  see the [closed-research register](../future-research.md#core-static-on-start----can-the-image-collect-static-files-by-itself).
- `--clear` is the default of `invoke static` in 1.7.6 and is passed explicitly, so files of an
  earlier image are removed.
- `invoke update` is not used: it also migrates and backs up.
- The collection output (about 100 INFO lines) is shown only on failure, last
  `ITREE_STATIC_LOG_TAIL` lines.

## Acceptance evidence

- `make ci`: all suites pass; `tests/test-up.sh` 8 passed. With the old `cmd_up` restored, 5 of 8
  fail.
- Throwaway instance `vli-static-test` (own copy, empty data directory, ports 38080/38443,
  exported CA): fresh `make up` exit 0 in about 75 s, `index-*.js` and favicon 200 over HTTPS;
  second `make up` 200; static directory emptied from inside the container gives 404, one
  `make up` restores 200; a planted stale `index-STALE000.js` is removed; `secret_key.txt`
  unchanged; no secret in the output. Instance removed afterwards.
- Finding: the image runs as root, so static files are root-owned; delete them from a container.

## Handoff

The change is in the working tree of branch `vli-04-static`, uncommitted, for owner review. Owner
actions: commit, merge, tag `v2.1.0` on the merge commit, publish the release, give KN the tag and
full SHA (plan task `release-v2-1-0`). 2.0.1 was never tagged; its notes became part of
[v2.1.0](../../release-notes/v2.1.0.md).
