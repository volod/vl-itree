# 0007 backup-restore restore-drill-evidence

Status: accepted

## Work contract

```markdown
#### restore-drill-evidence

The restore procedure is documented but has no recorded run against the current scripts, so an
owner cannot tell whether a 2.x backup restores an instance with working API tokens.

- Serves: `backup-restore` -- [Backup and restore](../design/spec.md#backup-and-restore)
- Agent status: RUN NEEDED
- Dependencies: a throwaway instance with its own data directory; no working-instance data.
- Outcome: a recorded drill shows that `make backup` followed by the documented restore brings
  back the database, the secret key and the CA, and that an API token issued before the backup
  is still accepted.
- Scope boundary: the documented procedure as written; fixes to it only where the drill fails.
  Off-host transport stays out of scope.
- Execution path: throwaway instance, `make up`, create a token, `make backup`, restore into a
  fresh data directory per [backup-restore.md](../backup-restore.md#restore), call the API with
  the token.
- Acceptance gates: the token call succeeds after the restore; the record holds the commands and
  results; the throwaway instance is removed; `make ci`.
- Documentation target: [Backup and restore](../backup-restore.md).
```

## Implementation and decisions

**Drill setup.** Two throwaway copies of the tracked files under the session scratchpad, each
with its own `.env` (per-run random database password, never printed), its own empty data
directory and its own instance and ports: `vli-drill` (28280/28643, admin user from `.env`) and,
for the new-host case, `vli-drill2` (28380/28743, a different database password, no admin
settings). TLS mode `internal`. InvenTree 1.7.6, PostgreSQL 17.12, the pinned digests. The API
token was kept in a mode-600 file and sent only as a header; it never appeared in output.

**Findings and fixes** (documentation only; the scripts passed):

| Finding | Severity | Resolution |
| --- | --- | --- |
| On a new host step 2 failed: `mkdir: cannot create directory '.data/volume': No such file or directory`, because nothing had created the data directory yet | medium | Step 2 runs `mkdir -p -m 700 .data` first (the mode the launcher uses; a no-op in place) |
| The page did not say that `.env` and owner TLS files are not in the backup, or whether a new database password works | medium | New paragraph before the steps; the new-host run used a new password and passed |
| `pg_restore` without `--single-transaction` can leave a half-loaded database after an error in the middle; a load after the first `make up` stops at `relation "account_emailaddress" already exists` (measured, exit 1, data unchanged) | low | `--single-transaction` in step 4; the page says to run step 4 before the first `make up`, and how to recover (`make down`, `rm -rf .data/volume/pgdb`, step 3 again; the recovery itself was not run) |
| Step 5 said tokens "must still work" but gave no way to check one; the linked upgrade step checks only version and web UI | low | Step 5 runs `make verify` and a `curl` with the header read from a mode-600 file (`-H @file`, checked against a local stub: 200 for the right token, 401 for a wrong one), and explains a `401` |
| Step 4 hardcodes the user and database name `inventree` | low | The comment names `db_user` and `db_name` in `metadata.txt` |
| `scripts/itree-backup.sh` header said the InvenTree container creates data files as root (stale since record 0003) | nit | Comment corrected; no code change |

The step numbers 1 to 5 stay, because [upgrade.md](../../upgrade.md#postgresql-major-upgrade)
refers to "steps 2 to 5". Restored files keep the modes of the original (`secret_key.txt` 644 in a
755 volume, inside the 700 data directory), so the restore exposes nothing new.

## Acceptance evidence

Run 1, in place (`vli-drill`, the documented procedure as written; step 4 with the
`vli-drill-db` container):

| Step | Command | Result |
| --- | --- | --- |
| Start | `make up` on an empty data directory | healthy, static collected (74 s) |
| Data | token from `GET /api/user/token/` (basic auth as the admin), a category, part `Drill part`, an attachment `media/attachments/part/1/attach.txt` | 200/201 |
| Baseline | token calls `/api/user/me/`, `/api/part/1/`, `/api/attachment/1/`; media file; wrong token | 200, 200, 200; 200; 401 |
| Backup | `make backup` | `Backup completed: .data/backups/20261218-150103`; server and worker restarted healthy; `keys_tar_contents=secret_key.txt config.yaml oidc.pem plugins.txt caddy/data/` |
| Change after backup | create part `Post-backup part` | 201 |
| 1 | `make down; mv .data/volume .data/volume.before-restore` | OK |
| 2 | `sha256sum -c SHA256SUMS`; `mkdir -m 755 .data/volume`; both `tar -xzf` | 4 x OK; 0 foreign-owned entries |
| 3 | `make db-up` | `vli-drill-db` healthy, empty database (0 tables) |
| 4 | `docker exec -i vli-drill-db pg_restore -U inventree -d inventree --no-owner --exit-on-error < db.dump` | exit 0; `part_part` holds only `Drill part` |
| 5 | `make up`; `make verify` (CA exported before the backup) | `InvenTree 1.7.6 (the pin), API version 570`; bundle HTTP 200 |
| Token | the same three calls with the pre-backup token | 200, 200, 200; parts: `['Drill part']` (the post-backup part is gone); wrong token 401 |
| Files | `cmp` of `secret_key.txt`, `oidc.pem`, `config.yaml` against `volume.before-restore`; media file over HTTPS against the uploaded file; CA fingerprint | identical; identical; `5C:33:A4:...:AA:AC` before and after |
| Ownership | `find .data/volume ! -user $(id -u) \| wc -l` | 0 |
| Load into a populated database | the step 4 command again, then with `--single-transaction` | both exit 1 at `relation "account_emailaddress" already exists`; one part, unchanged |

Run 2, new host (`vli-drill2`, fresh copy, no `.data`, a new `.env` with a different database
password and instance name; the backup copied to a separate "offline storage" directory):

| Step | Command | Result |
| --- | --- | --- |
| 2 as written | `mkdir -m 755 .data/volume` | failed: no such file or directory (finding 1) |
| 2 fixed | `mkdir -p -m 700 .data; mkdir -m 755 .data/volume`; both `tar -xzf` | `.data` 700, `volume` 755, both of the user |
| 3 | `make db-up` | `vli-drill2-db` healthy |
| 4 fixed | `docker exec -i vli-drill2-db pg_restore ... --no-owner --exit-on-error --single-transaction < db.dump` | exit 0 |
| 5 | `make up`; `make export-ca`; `make verify` | CA fingerprint `5C:33:A4:...:AA:AC` (unchanged); verify passed |
| Token | pre-backup token: `/api/user/me/`, `/api/part/1/`, `/api/attachment/1/` | 200, 200, 200 (`drilladmin`, `Drill part`); media file identical; wrong token 401; 0 foreign-owned entries |
| Negative control | `make down`; move `secret_key.txt` away; `make up` | InvenTree generated a new key; pre-backup token 401 |
| Key put back | `make down`; restore `secret_key.txt`; `make up` | pre-backup token 200 |
| Backup of the restored instance | `make backup`; `make verify` | completed; passed; 0 foreign-owned entries |

Gates: the token call succeeds after the restore (both runs); the commands and results are above;
the throwaway instances are removed (`make down` in both copies, no `vli-drill` container or
network left, 0 foreign-owned files, both copies and the offline copy deleted with a plain
`rm -rf`); `make ci` passes (see the handoff).

## Handoff

- Plan counts before: Agent Implementation Tasks 3 (CLEAR 1, RUN NEEDED 2), Human-Assisted 1
  (HUMAN-GATED 1). After: Agent Implementation Tasks 2 (CLEAR 1, RUN NEEDED 1), Human-Assisted 1.
- `pre-release-audit-v2-1-0` no longer requires this task; it still requires `ci-workflow`.
- `make ci` passes: guard 2, launcher 51, layout 23, repository 10, up 20, verify 28; no files or
  Docker objects left. `git diff --check` clean.
- Registry: `backup-restore` stays `shipped`; no status change.
- Owner actions: review and commit with the 2.1.0 working tree.
