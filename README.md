# InvenTree Stack (Docker)

## Quick start (new instance)

### Prerequisites

- Docker and Docker Compose v2.20 or newer (`docker compose`).
- `openssl` (optional, used to check owner-supplied certificates and print
  fingerprints).

```bash
cp .env.local.example .env.local && chmod 600 .env.local
# set INVENTREE_DB_PASSWORD (16+ characters, not a default)
bash run-itree.sh check      # validate; starts nothing
bash run-itree.sh up         # https://localhost:8443, internal CA
bash run-itree.sh export-ca  # root certificate for clients
```
By default everything listens on `127.0.0.1` only. To serve other machines,
see [docs/network-tls.md](docs/network-tls.md). For the **existing**
instance, follow the
[one-time migration](docs/upgrade.md#one-time-migration-of-the-existing-instance)
instead.

## Commands

```bash
bash run-itree.sh up                 # validate, then start or update (default)
bash run-itree.sh check              # validate and run "docker compose config"; starts nothing
bash run-itree.sh down               # stop and remove containers; deletes .env, keeps .env.local
bash run-itree.sh rotate-db-password # new random DB password
bash run-itree.sh export-ca [FILE]   # export the internal CA root (TLS mode internal)
bash run-itree.sh version            # pinned images and deployed InvenTree version
bash run-itree-dump.sh [--offline] [--no-restart]   # backup
```

## Documentation

| Document | Contents |
| --- | --- |
| [docs/configuration.md](docs/configuration.md) | Files, how the runtime `.env` is built, commands, **script constants** (`lib/itree-config.sh`), troubleshooting |
| [docs/secrets.md](docs/secrets.md) | Where secrets live, password policy, database password rotation |
| [docs/network-tls.md](docs/network-tls.md) | Published ports, remote access over HTTPS, certificate modes `internal` and `owner`, client trust |
| [docs/backup-restore.md](docs/backup-restore.md) | Backup contents (database, secret key, configuration, assets) and the restore procedure |
| [docs/upgrade.md](docs/upgrade.md) | Upgrade procedure, PostgreSQL major policy, release notes 1.0.7 to 1.7.6, one-time migration of the existing instance |
| [docs/pinned-images.md](docs/pinned-images.md) | Image tags, digests, and where pins are configured |
| [docs/kn-api-user.md](docs/kn-api-user.md) | Admin access to the web UI, read-only `kn-exchange` user and API token |
| [docs/development.md](docs/development.md) | Local development mode and validation |
| [docs/testing.md](docs/testing.md) | Offline test suite, static checks, rules for integration tests |
