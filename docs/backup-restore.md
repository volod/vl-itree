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
records it. Check out the vl-itree commit or tag that pins that version,
then:

```bash
# 1. Stop the stack and keep the current data aside (do not delete it yet)
make down
mv .data/volume .data/volume.before-restore

# 2. Restore keys/configuration and assets into a fresh volume
D=.data/backups/<timestamp>
(cd "$D" && sha256sum -c SHA256SUMS)
mkdir -m 755 .data/volume
tar -C .data/volume -xzf "$D/keys.tar.gz"     # secret_key.txt, config.yaml, oidc.pem, caddy/data
tar -C .data/volume -xzf "$D/assets.tar.gz"   # media, static, plugins

# 3. Start only the database. A fresh data directory adopts the password in
#    .env.
make db-up

# 4. Load the dump into the empty database (container inventree-db, or
#    <ITREE_INSTANCE>-db for a named instance)
docker exec -i inventree-db pg_restore -U inventree -d inventree --no-owner --exit-on-error < "$D/db.dump"

# 5. Start everything and verify; existing API tokens must still work
make up
```
The example uses the default `ITREE_DATA_DIR` (`.data`); use yours if you
moved it. For the verification in step 5, see
[upgrade.md](upgrade.md#upgrade-procedure), step 4. Delete
`.data/volume.before-restore` only after the checks pass; it belongs to the
user who runs the stack, so no `sudo` is needed (a volume from vl-itree 2.0.x
still holds root-owned files: `sudo rm -rf`). Restore the archives as that
user, not with `sudo`, or `make up` refuses the volume.
