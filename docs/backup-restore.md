# Backup and restore

What a backup contains, how to take one, and how to restore it, including
the secret key and configuration files.

Back to the [README](../README.md).

## Backup

```bash
make backup                 # stop server+worker, dump, start again
make backup-offline         # stop everything except the database
make backup-before-upgrade  # offline, and leave it stopped (before an upgrade)
```
The targets run `scripts/itree-backup.sh` (`--offline`, `--no-restart`).
The output goes to `.data/backups/<timestamp>/` (directory mode 700, files
mode 600). File names and contents are defined in `scripts/lib/config.sh`
(`ITREE_DUMP_*`, `ITREE_BACKUP_*`).

| File | Contents |
| --- | --- |
| `db.dump` | `pg_dump -Fc` of the InvenTree database |
| `keys.tar.gz` | **Secret.** `secret_key.txt`, `config.yaml`, `oidc.pem`, `plugins.txt` (if present), `caddy/data/` (internal CA) |
| `assets.tar.gz` | `media/`, `static/`, `plugins/`, legacy `config/` (those present) |
| `metadata.txt` | Timestamp, mode, data directory, instance, deployed and pinned images, PostgreSQL version, database name and user. No secrets. |
| `SHA256SUMS` | Checksums of the files above |

Since InvenTree 1.6.0, API tokens are stored as an HMAC peppered with the
Django secret key. A restore without `secret_key.txt` invalidates every API
token. `oidc.pem` signs OAuth2/OIDC tokens; the OAuth2 provider is on by
default since 1.6.0. The backup therefore fails if `secret_key.txt` or
`config.yaml` is missing.

How the backup works:
- The database is read inside its container over the local socket, so no
  password is passed or stored.
- Data-directory files are read inside the database container, which runs
  as the owner of the volume ([data ownership](configuration.md#data-ownership)).
  Backup files belong to the user who runs `make`.
- If the database container is not running, it is started for the dump and
  stopped again afterwards.
- On any error, the stopped services are started again and the partial
  directory is renamed to `<timestamp>.incomplete`.
- `--offline` keeps the database running, because `pg_dump` needs it, but
  nothing else can reach the database.

Copy finished backups to offline storage and protect them like passwords.

## Restore

Restore with the same InvenTree version that made the backup; `metadata.txt`
records it. Check out the vl-itree commit or tag that pins that version.

The backup does not contain `.env`, the owner settings. Keep a copy of it
with the backup and protect it the same way, because it holds the database
password. On a new host, put that copy back as `.env`, or write a new one
(`make init`, then the instance, ports and site URL of the old instance):
step 4 loads the dump into the database that step 3 creates with the password
in `.env`, so a new password works, and existing API tokens still work.
Owner TLS certificate files are not in the backup either.

Then:

```bash
# 1. Stop the stack and keep the current data aside (do not delete it yet).
#    Skip this step on a new host.
make down
mv .data/volume .data/volume.before-restore

# 2. Restore keys/configuration and assets into a fresh volume
D=.data/backups/<timestamp>                   # or the copy from offline storage
(cd "$D" && sha256sum -c SHA256SUMS)
mkdir -p -m 700 .data                         # only creates it on a new host
mkdir -m 755 .data/volume
tar -C .data/volume -xzf "$D/keys.tar.gz"     # secret_key.txt, config.yaml, oidc.pem, caddy/data
tar -C .data/volume -xzf "$D/assets.tar.gz"   # media, static, plugins

# 3. Start only the database. A fresh data directory adopts the password in
#    .env.
make db-up

# 4. Load the dump into the empty database (container inventree-db, or
#    <ITREE_INSTANCE>-db for a named instance; user and database name as
#    db_user and db_name in metadata.txt)
docker exec -i inventree-db pg_restore -U inventree -d inventree --no-owner --exit-on-error --single-transaction < "$D/db.dump"

# 5. Start everything and verify; existing API tokens must still work
make up
make verify
```
The example uses the default `ITREE_DATA_DIR` (`.data`); use yours if you
moved it.

Step 4 must run before the first `make up` on the restored volume: once the
server has started, it has created its tables and `pg_restore` stops at
`relation ... already exists`. With `--single-transaction` a failed load
leaves the database empty, so the step can be repeated. If the server was
started too early: `make down`, `rm -rf .data/volume/pgdb`, then step 3 again.

Verify in step 5:
- `make verify` checks the version and the web UI
  ([upgrade.md](upgrade.md#upgrade-procedure), step 4). The internal CA comes
  back with `caddy/data`, so clients that trusted it before still do.
- Call the API with a token issued before the backup. Put the header in a
  file of mode 600, so the token stays out of the shell history and the
  process list (`Authorization: Token <token>` on one line), then:

  ```bash
  curl -q -sS -o /dev/null -w '%{http_code}\n' --cacert .data/root-ca.crt \
    -H @token-header.txt https://localhost:8443/api/user/me/
  ```

  `200` means the token is accepted. `401` means the secret key was not
  restored: InvenTree has generated a new `secret_key.txt`, which invalidates
  every API token. Stop the stack, put `secret_key.txt` from `keys.tar.gz`
  back and start it again. Use your site URL, and `--cacert` only in TLS
  mode `internal`.

Delete `.data/volume.before-restore` only after the checks pass; it belongs to the
user who runs the stack, so no `sudo` is needed (a volume from vl-itree 2.0.x
still holds root-owned files: `sudo rm -rf`). Restore the archives as that
user, not with `sudo`, or `make up` refuses the volume.

The procedure was last run end to end, in place and on a new host, in
[record 0007](impl/records/0007-backup-restore-restore-drill-evidence.md).
