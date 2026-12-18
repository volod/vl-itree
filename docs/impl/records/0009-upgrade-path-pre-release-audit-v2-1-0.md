# 0009 upgrade-path pre-release-audit-v2-1-0

Status: accepted (verdict: go; ships in 2.1.0; release: [record 0011](0011-upgrade-path-release-v2-1-0.md))

## Work contract

```markdown
#### pre-release-audit-v2-1-0

Each planned task is accepted on its own, and [record 0004](records/0004-adhoc-release-audit.md)
audited the tree before they landed. Nobody has reviewed the combined tree that becomes 2.1.0, or
run the documented 2.0.0 to 2.1.0 upgrade that KN will follow on its existing instance.

- Serves: `upgrade-path` -- [Upgrade path](../design/spec.md#upgrade-path)
- Agent status: RUN NEEDED
- Requires: `ci-workflow`
- Dependencies: a throwaway instance for the runs
  ([testing](../guide/testing.md#integration-checks-with-containers)); a worktree of tag `v2.0.0`.
- Outcome: a new audit record gives a go or no-go verdict for 2.1.0. It lists each finding with
  its severity and resolution, and it covers the full diff from `v2.0.0`: scripts, Compose
  deviations, pins, ownership, secrets handling, tests, the specification, the plan, the
  current-state pages and the release notes.
- Scope boundary: review the release, then fix only what blocks it. Every other finding goes to
  an open or new plan task. Optional tasks do not gate the verdict. No new capability, no pin
  change, no commit or tag.
- Execution path: `git diff v2.0.0` and a pass over the [AGENTS.md](../../AGENTS.md) rules;
  re-check the open findings of record 0004. Then run on one throwaway instance: start it from
  the `v2.0.0` worktree, write data and issue an API token, follow
  [From 2.0.0 to 2.1.0](../upgrade.md#from-200-to-210) with the working tree (if sudo is
  unavailable, run the `chown` from a container), then run `make verify`, `make backup`, and a
  call with the old token.
- Acceptance gates: no open finding of high severity; the upgraded instance passes `make verify`,
  the old token is accepted, and no foreign-owned file is under the data volume; the throwaway
  instance and the worktree are removed; `make ci`. The record holds the exact commands and
  results. If the verdict is no-go, the release task stays blocked and each blocker gets a plan
  task.
- Documentation target: [Release notes v2.1.0](../release-notes/v2.1.0.md) and a new record in
  [records](records/README.md).
```

Links in the block are as written in the plan (relative to `docs/impl/`).

## Verdict

**Go for 2.1.0.** No finding of high severity. The documented upgrade from a 2.0.0 instance with
data and an API token works as written; the combined tree passes `make ci`. The release still
needs the owner actions of `release-v2-1-0`, including the first CI run on the pull request
(record 0008).

## Scope and method

- **Requires.** `ci-workflow` was still open; it was implemented first (record 0008), so this
  audit covers the CI workflow too. Its only open gate, the first run on GitHub, needs the owner
  and moved to `release-v2-1-0`.
- **Diff.** `git diff v2.0.0` against branch `vli-04-static` (`e61a103`, pushed, not merged)
  plus the working tree of this session: 52 files at the start, about 3000 lines added.
  Read in full: `scripts/itree.sh`, `scripts/lib/ownership.sh`, `scripts/lib/verify.sh`, the
  changes to `config.sh`, `render.sh`, `secrets.sh`, `common.sh`, `itree-backup.sh`, the
  Compose file and `docker/defaults.env`, the make files, the test harness and every changed
  suite, the specification, the plan, records 0001 to 0007, the release notes and every changed
  operator page.
- **Pins.** `docker/versions.env` is identical to `v2.0.0` (InvenTree 1.7.6, PostgreSQL 17.12,
  Redis 7.4.12-alpine, Caddy 2.11.9-alpine, same digests); the Caddyfile still matches upstream
  1.7.6 outside the marked blocks (test). No pin changed.
- **Compose deviations.** The new ones (`user:` for database, cache and proxy; the root-to-user
  entrypoint, the repeated command, `HOME` and `PYTHONUSERBASE` for server and worker) are listed
  in the file header and explained beside each service. The repeated command equals the image
  command (test, run locally with the image present).

## Findings and decisions

| # | Finding | Severity | Resolution |
| --- | --- | --- | --- |
| 1 | `docker/defaults.env`, Data ownership and the release notes promise that `ITREE_UID`/`ITREE_GID` run the stack for a service account "from a root-run systemd unit". On a first start that is refused: `make` creates the missing volume directories as the user who runs it, and the ownership check then refuses them. The existing case in `tests/test-up.sh` (a volume of the invoking user, another `ITREE_UID`) shows exactly this mechanism. The refusal is loud, touches nothing and prints the `chown`. | medium | Documentation corrected in all three places: the volume must already belong to the account (run the first `make up` as the account, or give it a volume it owns with all of `ITREE_VOLUME_DIRS`). No code change: creating the directories for the account would be a step that writes the volume as root, which `AGENTS.md` forbids. Not run as root on a host. |
| 2 | A backup that has to start the database refuses foreign-owned data (`ensure_db_running`), but no test proved it (record 0004, finding 5). | low | New case in `tests/test-up.sh`; with `itree_require_own_data` removed from `scripts/itree-backup.sh` (scratch copy) it fails: up suite 20 passed, 1 failed. |
| 3 | `git diff --check v2.0.0` failed: `.gitignore` ended with a blank line. | low | Removed. |
| 4 | The plan task `release-v2-1-0` said the 2.1.0 changes were "in the working tree ..., not yet committed"; they are committed and pushed on `vli-04-static`, not merged. Record 0002 still said "open (owner review)", although the owner committed it (`d020e9f`). | low | Task rewritten (state, gates); record 0002 marked accepted with a dated note. |
| 5 | The upgrade page offered only `sudo chown`. An operator in the `docker` group without `sudo` had no documented way to keep the data. | low | Added the `chown` in a container of the pinned Redis image (digest read from `docker/versions.env`, so no tag is repeated), the command this drill used; the documented text was run verbatim on a scratch directory (1 foreign entry, then 0). Configuration points to it. |
| 6 | Record 0003 left Caddy on ports below 1024, now that it runs as the user, unchecked. | low | Checked on the throwaway instance: HTTP 880 and HTTPS 844 work (`net.ipv4.ip_unprivileged_port_start=0` inside the container); documented in Data ownership. |
| 7 | The InvenTree and PostgreSQL images ship setuid-root binaries (`su`, `mount`, `umount`, `passwd`, `chsh`, `chfn`, `gpasswd`, `newgrp`; `ssh-keysign` in InvenTree; Redis and Caddy have none), and no service sets `no-new-privileges`. Root has no password in these images, so no path back to root is known; 2.0.0 ran every container as root, so this is no regression. | low | New optional plan task `no-new-privileges` (`validated-configuration`). |
| 8 | Comments in `scripts/lib/config.sh` and `provision_dirs` said the volume needs mode 755 because PostgreSQL runs as another user; stale since record 0003. | nit | Comments corrected. The mode stays 755, as in 2.0.x and the restore steps; the data directory (700) keeps other users out. |
| 9 | The configuration file table lacked `verify` and `scripts/lib/verify.sh`; `make/config.mk` described `CA_FILE` only for `export-ca`; the README entry of the 2.1.0 notes omitted `make verify`, the restore drill and CI. | nit | Corrected. |
| 10 | The header of `verify.sh` said "nothing is written", but `verify` renders the runtime env like every command (`verify --dev` writes development values while a normal stack may run; every command renders it again before use, and running containers keep their environment). | nit | Comment made exact; no behavior change. |
| 11 | `kn-api-user.md` names the default instance's server container and the invoking user's ids (pre-existing). | nit | One sentence for named instances and explicit `ITREE_UID`/`ITREE_GID`. |
| 12 | The helpers of `scripts/lib/verify.sh` use the prefix `verify_` and `render_owner` follows `render.sh`'s `render_*`, not `itree_`; the functions other files call (`itree_verify`, `itree_owner`, `itree_require_*`) do. | nit | Kept: file-private helpers carry their file's prefix. |
| 13 | Shell files above about 250 lines: `scripts/itree.sh` 298 (257 in 2.0.0), `common.sh` 327, `render.sh` 304, three suites. `AGENTS.md` says "aim" and to split only at a clear seam. | nit | Kept. |

Record 0004 re-checked: finding 1 (root `docker exec`) is documented on every page that shows an
exec, now also for named instances; 4 (command drift) is tested and skips only without the
image (CI); 5 is closed by finding 2 above; 6 (rootless, userns-remap) is refused since
record 0006; 7, 8 and 10 stay as decided (no new evidence); 9 is unchanged.

`AGENTS.md` pass: nothing committed, pushed or tagged (the worktree was created and removed);
no working instance on the host (no container ran before the drill); secrets never printed (the
token and the admin password lived in mode-600 files, the token was sent with `-H @file`, the
rotated password was checked absent from the output without printing it), all removed; pins
unchanged; no hardcoded paths or constants (tests); no new host dependency; every container
writes as the user (measured); offline suites behind the shim with the garbage guard; ASCII.

## Acceptance evidence

Throwaway instance `vli-upgrade`: `git worktree add --detach <scratchpad>/vli-upgrade v2.0.0`
(`d94ec75`); `make init` (2.0.0, random database password), then in `.env`
`ITREE_INSTANCE=vli-upgrade`, ports 28480/28843, site URL `https://localhost:28843`, TLS
`internal`, and an admin user with a random password (also in a mode-600 netrc file for basic
auth). Host user 1000:1000, Docker 29.10.2, Compose 5.8.1; all pinned images were local, nothing
was pulled.

| Step | Command | Result |
| --- | --- | --- |
| Start 2.0.0 | `make check`; `make up` (v2.0.0) | OK; exit 0 ("InvenTree is starting"); all five healthy after 69 s |
| CA | `make export-ca` | root `64:12:98:...:67:89` |
| Token | `GET /api/user/token/` with basic auth from the netrc file, written to a mode-600 header file | issued, never printed |
| Data | `POST /api/part/category/`, `/api/part/` (`Pre-upgrade part`), `/api/attachment/` (`media/attachments/part/1/attach.txt`) | pk 1, 1, 1 |
| Baseline | `GET /api/`; `/api/user/me/` with the token; a wrong token; the web bundle | InvenTree 1.7.6, API 570; 200; 401; `/static/web/assets/index-IgIktkoT.js` 404 (INVE-E1, the 2.0.0 bug) |
| 2.0.0 ownership | `find` as root in a container, volume mounted read-only | 2613 of 2620 entries not 1000:1000: 2559 `999:999` (pgdb), 35 `0:0`, 17 `0:1000`, `999:0` and `999:1000` once each |
| Stop | `make down` (v2.0.0) | containers and network removed |
| Update checkout | `git checkout --detach e61a103`, then the uncommitted working tree copied on top | `diff -rq` against the working tree: identical (except `.env`, `.data`) |
| Before the chown | `make up` (2.1.0) | make exit 2: "holds files that do not belong to 1000:1000, for example: ./redis ./backup ./plugins ...", both fixes, "Nothing was started"; 0 containers; owner, mode and path listing of the volume unchanged (hash `d254cbf8e9f87d6f`, 2223 entries) |
| Upgrade (keep the data) | `make down && docker run --rm --network none --user 0:0 --entrypoint chown -v <copy>/.data/volume:/v redis@<pinned digest> -R 1000:1000 /v && make up` (the documented chain; `sudo chown` run in a container, as the task allows) | exit 0 after 41 s; static files collected; all five healthy |
| Verify | `make verify` (CA exported under 2.0.0) | exit 0: `InvenTree 1.7.6 (the pin), API version 570`; `index-IgIktkoT.js (HTTP 200, 1123408 bytes)` |
| Old token | `/api/user/me/`, `/api/part/1/`, `/api/attachment/1/` | 200, 200, 200; parts: `Pre-upgrade part` ("written by vl-itree 2.0.0"); the media file over HTTPS equals the upload; wrong token 401 |
| Keys | sha256 of `secret_key.txt`, `oidc.pem`, the exported CA | unchanged |
| Ownership | `find .data ! -user 1000 -o ! -group 1000`; `docker top` | 0; every process 1000:1000 (database 13, cache 1, server 6, worker 10, proxy 1) |
| Backup | `make backup` | exit 0: `backups/20261218-152517` with `db.dump`, `keys.tar.gz`, `assets.tar.gz`, `metadata.txt`, `SHA256SUMS`, all 1000:1000 mode 600; `sha256sum -c` 4 x OK; keys `secret_key.txt config.yaml oidc.pem plugins.txt caddy/data/`; `inventree_container_version=1.7.6` |
| After the backup | `make verify`; the old token | passed; 200, 200; 0 foreign entries |
| Repeated start | `make up`; `make verify` | exit 0; passed |
| Ports below 1024 | ports 880/844 and site URL `https://localhost:844` in `.env`; `make up`; `make verify`; `http://127.0.0.1:880/api/` | exit 0; passed; 308 to `https://localhost:844/api/`; proxy process 1000:1000; `ip_unprivileged_port_start` 0 in the container. Then the original ports: `make up`, `make verify` passed |
| CA again | `make export-ca CA_FILE=<scratchpad>/ca-after.crt` | identical to the 2.0.0 export; file 1000:1000, mode 644 |
| Version | `make version` | `Deployed InvenTree: 1.7.6` |
| Rotation | `make rotate-db-password` | exit 0; the `.env` line changed (mode 600); the new password does not occur in the output; `make verify` passed; old token 200; 0 foreign entries |
| Repository | `git status --short --ignored` in the copy | only `.env` and `.data/` (ignored): no runtime output in the tree |
| Removal | `make down`; `git worktree remove --force`; `git worktree prune` | 0 foreign entries before; the directory was deleted without `sudo`; no `vli-upgrade` container, network or volume left; the scratch secrets deleted |

Not run: the "start fresh" path of the upgrade page (`rm -rf` of the volume, then `make up`;
the fresh start itself is covered by records 0003, 0005 and 0007), and a start as root with
`ITREE_UID` set (finding 1; needs root on the host).

Gates: no open finding of high severity; `make verify` passed on the upgraded instance, the old
token was accepted, and no foreign-owned file was under the volume; the throwaway instance and
the worktree are removed; `make ci` passes (handoff).

## Handoff

- Plan counts before: Agent Implementation Tasks 2 (CLEAR 1, RUN NEEDED 1), Human-Assisted 1
  (HUMAN-GATED 1). After: Agent Implementation Tasks 1 (RUN NEEDED 1, the optional
  `no-new-privileges`), Human-Assisted 1 (HUMAN-GATED 1, `release-v2-1-0`, no longer waiting).
- `make ci` passes: guard 2, launcher 51, layout 23, repository 11, up 21, verify 28; no files or
  Docker objects left. `git diff --check` and `git diff --check v2.0.0` clean.
- Registry: no status change (all `shipped`).
- Owner actions: review and commit the working tree (records 0008 and 0009 and their changes);
  open the pull request from `vli-04-static` to `main` and confirm the `make ci` run; merge; tag
  `v2.1.0` on the merge commit; publish the release with the notes; give KN the tag and the full
  commit SHA.
- KN, on its existing instance: one `chown` of the volume (with `sudo`, or the container
  command of the upgrade page) before the first `make up` with 2.1.0, then `make verify`.
