# InvenTree Stack (Docker)

A hardened Docker Compose deployment of [InvenTree](https://inventree.org):
images pinned by digest, HTTPS through Caddy, loopback-only defaults, checked
secrets, backups that include the secret key, and more than one instance per
host.

## Quick start (new instance)

### Prerequisites

- Docker and Docker Compose v2.20 or newer (`docker compose`), GNU make. A
  rootful daemon without `userns-remap`, with your user in the `docker` group;
  rootless Docker is refused
  ([why](docs/configuration.md#rootless-docker-and-userns-remap)).
- `openssl` (optional, used to check owner-supplied certificates and print
  fingerprints).
- `curl` (optional, used only by `make verify`).

```bash
make init        # .env from .env.example, with a random database password
make check       # validate; starts nothing
make up          # https://localhost:8443, internal CA
make export-ca   # root certificate for clients: .data/root-ca.crt
make verify      # the API and the web UI answer over the site URL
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
| `make up` / `make up-dev` | Validate, start or update the stack, wait until it is healthy, collect the static files (`-dev`: [development mode](docs/guide/development.md#development-mode)) |
| `make down` | Stop and remove the containers; keeps `.env` and the data |
| `make status` / `make logs [SERVICE=...]` | Containers of this instance / follow their logs |
| `make db-up` | Start only the database (restore, maintenance) |
| `make version` | Pinned images and the deployed InvenTree version |
| `make export-ca [CA_FILE=...]` | Export the internal CA root (TLS mode `internal`) |
| `make verify [CA_FILE=...]` / `make verify-dev` | Check over the site URL that the running instance serves its API at the pinned version and its web UI; read-only, needs `curl` |
| `make rotate-db-password` | New random database password |
| `make prune-images` | Remove InvenTree images and cached tarballs of earlier pins |
| `make backup` / `make backup-offline` / `make backup-before-upgrade` | [Backups](docs/backup-restore.md) |
| `make test` / `make shell-lint` / `make ci` | [Offline checks](docs/guide/testing.md) |
| `make plan-status` | Plan task counts and the next task per lane ([planning workflow](docs/guide/planning-workflow.md)) |

## Layout

| Path | Contents |
| --- | --- |
| `Makefile`, `make/` | Entry points (`make help`) |
| `scripts/` | `itree.sh` (stack), `itree-backup.sh` (backup), `lib/` (shared shell code; constants in `lib/config.sh`) |
| `docker/` | Compose files, the vendored Caddyfile, `defaults.env` (every setting and its default) and `versions.env` (image pins) |
| `.env.example` | The settings an owner usually changes; `make init` copies it to `.env` |
| `.env` | Owner settings and secrets (untracked, mode 600) |
| `.data/` | Everything the stack writes (untracked): runtime env, data volume, backups, image cache, exported CA |
| `docs/` | Operator pages (`docs/*.md`), specification (`design/`), contributor guides (`guide/`), plan and records (`impl/`), release notes |
| `tests/` | Offline tests |
| `.github/workflows/` | CI: `make ci` on every pull request and push to `main` ([testing](docs/guide/testing.md#continuous-integration)) |
| `AGENTS.md`, `CLAUDE.md`, `GEMINI.md` | Rules for coding agents and contributors |

## Documentation

[docs/README.md](docs/README.md) says which document owns which question. In short: the
[specification](docs/design/spec.md) states what vl-itree promises and how each promise is
evaluated, the [plan](docs/impl/plan.md) lists only remaining work, the operator pages below
describe what exists ([current implementation](docs/impl/current.md)), and
[task records](docs/impl/records/README.md) keep the evidence that closed a task.

| Document | Contents |
| --- | --- |
| [docs/configuration.md](docs/configuration.md) | Files, settings and defaults, how the runtime env is built, data ownership, more than one instance on a host, **script constants** (`scripts/lib/config.sh`), troubleshooting |
| [docs/secrets.md](docs/secrets.md) | Where secrets live, password policy, database password rotation |
| [docs/network-tls.md](docs/network-tls.md) | Published ports, the optional loopback database port, remote access over HTTPS, certificate modes `internal` and `owner`, client trust |
| [docs/backup-restore.md](docs/backup-restore.md) | Backup contents (database, secret key, configuration, assets) and the restore procedure |
| [docs/upgrade.md](docs/upgrade.md) | From 2.0.0 to 2.1.0, from 1.x to 2.0, upgrade procedure, PostgreSQL major policy, InvenTree release notes 1.0.7 to 1.7.6 |
| [docs/pinned-images.md](docs/pinned-images.md) | Image tags, digests, and where pins are configured |
| [docs/kn-api-user.md](docs/kn-api-user.md) | Admin access to the web UI, read-only `kn-exchange` user and API token |
| [docs/guide/development.md](docs/guide/development.md) | Setup, layout, development mode, changing the scripts, releases |
| [docs/guide/testing.md](docs/guide/testing.md) | Offline test suite, static checks, rules for integration tests |
| [docs/release-notes/v2.1.0.md](docs/release-notes/v2.1.0.md) | Release notes of vl-itree 2.1.0 (web UI static files, `make verify`, containers run as the user who runs make with `no-new-privileges`, restore drill, agent workflow and CI) |
| [docs/release-notes/v2.0.0.md](docs/release-notes/v2.0.0.md) | Release notes of vl-itree 2.0.0 |

## Agent support

[AGENTS.md](AGENTS.md) holds the rules for every coding agent and contributor: never commit, push
or release without being asked, never touch a working instance, keep secrets out of output, test
every change, and keep the project a thin envelope around the InvenTree images. Codex and Cursor
read it directly, [CLAUDE.md](CLAUDE.md) imports it, and [GEMINI.md](GEMINI.md) points to it.
Details: [agent instructions](docs/guide/development.md#agent-instructions).
