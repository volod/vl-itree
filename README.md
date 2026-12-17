# InvenTree Stack (Docker)

A hardened Docker Compose deployment of [InvenTree](https://inventree.org):
images pinned by digest, HTTPS through Caddy, loopback-only defaults, checked
secrets, backups that include the secret key, and more than one instance per
host.

## Quick start (new instance)

### Prerequisites

- Docker and Docker Compose v2.20 or newer (`docker compose`), GNU make.
- `openssl` (optional, used to check owner-supplied certificates and print
  fingerprints).

```bash
make init        # .env from .env.example, with a random database password
make check       # validate; starts nothing
make up          # https://localhost:8443, internal CA
make export-ca   # root certificate for clients: .data/root-ca.crt
```
By default everything listens on `127.0.0.1` only. To serve other machines,
see [docs/network-tls.md](docs/network-tls.md). Coming from vl-itree 1.x?
Follow [From 1.x to 2.0](docs/upgrade.md#from-1x-to-20) first.

## Commands

`make help` lists every target:

| Target | Effect |
| --- | --- |
| `make init` | Create `.env` from `.env.example` with a random database password |
| `make check` / `make check-dev` | Validate the configuration and the compose files; starts nothing |
| `make up` / `make up-dev` | Validate, then start or update the stack (`-dev`: [development mode](docs/development.md)) |
| `make down` | Stop and remove the containers; keeps `.env` and the data |
| `make status` / `make logs [SERVICE=...]` | Containers of this instance / follow their logs |
| `make db-up` | Start only the database (restore, maintenance) |
| `make version` | Pinned images and the deployed InvenTree version |
| `make export-ca [CA_FILE=...]` | Export the internal CA root (TLS mode `internal`) |
| `make rotate-db-password` | New random database password |
| `make prune-images` | Remove InvenTree images and cached tarballs of earlier pins |
| `make backup` / `make backup-offline` / `make backup-before-upgrade` | [Backups](docs/backup-restore.md) |
| `make test` / `make shell-lint` / `make ci` | [Offline checks](docs/testing.md) |

## Layout

| Path | Contents |
| --- | --- |
| `Makefile`, `make/` | Entry points (`make help`) |
| `scripts/` | `itree.sh` (stack), `itree-backup.sh` (backup), `lib/` (shared shell code; constants in `lib/config.sh`) |
| `docker/` | Compose files, the vendored Caddyfile, `defaults.env` (every setting and its default) and `versions.env` (image pins) |
| `.env.example` | The settings an owner usually changes; `make init` copies it to `.env` |
| `.env` | Owner settings and secrets (untracked, mode 600) |
| `.data/` | Everything the stack writes (untracked): runtime env, data volume, backups, image cache, exported CA |
| `docs/`, `tests/` | Documentation and offline tests |

## Documentation

| Document | Contents |
| --- | --- |
| [docs/configuration.md](docs/configuration.md) | Files, settings and defaults, how the runtime env is built, more than one instance on a host, **script constants** (`scripts/lib/config.sh`), troubleshooting |
| [docs/secrets.md](docs/secrets.md) | Where secrets live, password policy, database password rotation |
| [docs/network-tls.md](docs/network-tls.md) | Published ports, the optional loopback database port, remote access over HTTPS, certificate modes `internal` and `owner`, client trust |
| [docs/backup-restore.md](docs/backup-restore.md) | Backup contents (database, secret key, configuration, assets) and the restore procedure |
| [docs/upgrade.md](docs/upgrade.md) | From 1.x to 2.0, upgrade procedure, PostgreSQL major policy, InvenTree release notes 1.0.7 to 1.7.6 |
| [docs/pinned-images.md](docs/pinned-images.md) | Image tags, digests, and where pins are configured |
| [docs/kn-api-user.md](docs/kn-api-user.md) | Admin access to the web UI, read-only `kn-exchange` user and API token |
| [docs/development.md](docs/development.md) | Local development mode |
| [docs/testing.md](docs/testing.md) | Offline test suite, static checks, rules for integration tests |
| [docs/release-notes/v2.0.0.md](docs/release-notes/v2.0.0.md) | Release notes of vl-itree 2.0.0 |
