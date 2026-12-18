# 0004 adhoc release-audit

Status: accepted (ships in 2.1.0; release: [record 0011](0011-upgrade-path-release-v2-1-0.md))

## Work contract

Direct request: audit the working tree (records 0001, 0002, 0003) for release as vl-itree 2.1.0,
fix what blocks the release, and keep the planned tasks for later; the owner releases after them.

## Findings and decisions

| # | Finding | Severity | Resolution |
| --- | --- | --- | --- |
| 1 | A root `docker exec` into server or worker that writes files (for example the old repair command `invoke static`) leaves root-owned files, and the next `make up` refuses the volume. Verified on a throwaway instance: 2022 root-owned files after one root `invoke static`. Docker has no per-container default exec user while the container must start as root. | high | Documented `docker exec -u "$(id -u):$(id -g)"` in configuration (Data ownership), upgrade and `kn-api-user.md`; the refusal message names the cause. KN's account provisioning (`manage.py shell` as root) was verified to write no file. |
| 2 | 2.0.1 was never tagged, but notes, upgrade section, README and plan referred to it. | high | Folded into one release: `docs/release-notes/v2.1.0.md` (2.0.1 notes removed), upgrade section "From 2.0.0 to 2.1.0", plan task `release-v2-1-0`. |
| 3 | The upgrade and configuration snippets listed `chown` and `rm -rf` in one block; pasting it would delete kept data. | high | Split into two separate blocks. |
| 4 | The compose file repeats the image CMD of the server; a pin change could silently drift. | medium | `tests/test-launcher.sh` compares it with `docker image inspect` (skipped when the image is not local); fails on drift. |
| 5 | The refusal of foreign-owned data was tested for `up` and `db-up` only. | low | Added `rotate-db-password`. The backup path (`ensure_db_running`) stays covered by review only. |
| 6 | Rootless Docker and `userns-remap` invert the id mapping; not detected. | medium | Documented as unsupported; optional research task `rootless-docker-ownership`. |
| 7 | The ownership check is strict about the group: a data directory with a setgid group gives false refusals. | low | Kept: the message is explicit and the fix is one `chown`. |
| 8 | The ownership check walks the whole volume on every start; large media trees cost time. | low | Kept; measure if an instance reports slow starts. |
| 9 | Healthchecks of server and worker run as root. | none | Verified: they read `/tmp` or call HTTP and write nothing to the volume. |
| 10 | Commands run by different host users render different ids. | low | The second user's command refuses the first user's volume; documented behavior, no change. |

## Acceptance evidence

- `make ci` passes: launcher 51, layout 22, repository 10, up 11, guard 2; no files or Docker
  objects left. The command-drift and refusal checks fail when their target is broken.
- Throwaway instance `vli-audit-test`: fresh `make up` with 0 foreign entries; root
  `manage.py shell` added none; root `invoke static` added 2022 and `make up` refused; `-u` exec
  added none. Removed afterwards.

## Handoff

Planned tasks first (`make plan-status`), then the owner releases 2.1.0 (`release-v2-1-0`). KN
needs a note for its existing instances: one `chown` or a fresh volume before the first `make up`
with 2.1.0.
