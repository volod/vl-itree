# vl-itree Specification

Back to the [documentation index](../README.md).

## Purpose

vl-itree runs [InvenTree](https://inventree.org) from its official container images with a
production-grade operating envelope: pinned images, refused unsafe settings, HTTPS, backups that
can actually restore an instance, a safe upgrade path, and more than one instance per host. An
owner can run a working instance from one checkout and a few `make` targets, and a fresh
contributor or agent can change it without reconstructing unwritten rules.

The specification is living. A need found during work enters through
[Extending this specification](#extending-this-specification); behavior without a specified
boundary and evaluation is outside the project until those are declared.

## Design principles

- **Thin envelope.** Upstream owns the application, the images and the base Compose recipe.
  vl-itree adds configuration, validation, lifecycle commands, backups and documentation, and
  lists every deviation from upstream. It builds no image and patches no InvenTree code.
- **Production first, safe by default.** Every default is safe for a working instance: loopback
  binding, HTTPS, no placeholder secrets, images pinned by digest, health-gated start. Development
  shortcuts are explicit (`--dev`) and loud.
- **Refuse before start.** A configuration that is unsafe or inconsistent is refused before any
  container starts, with a message that names the key and never its value.
- **Loud failure.** A step that fails stops the command with a non-zero exit, names the step and
  says how to retry. A stack that runs but cannot serve its promise (for example a web UI without
  static files) counts as failed.
- **Data is sacred.** Commands never delete the data directory, the secret key, the CA or the API
  tokens. Backups include everything a restore needs.
- **The operator owns the data.** Every container runs as the user who runs the stack (never
  root), so everything under the data directory belongs to that user and can be managed without
  `sudo`. Data of another owner is refused, never silently changed.
- **Single source per fact.** Defaults, pins and constants each live in one file, and the tests
  read them from there.
- **Verifiable offline.** `make ci` proves the scripts without reaching a container; heavier
  evidence comes from a throwaway instance, never from a working one.

The trust chain is:

```text
operator problem -> bounded capability -> evaluation -> plan task
                 -> scripts and tests -> current-state documentation -> release notes
```

## Scope and boundaries

In scope: a single-host Docker Compose deployment of InvenTree with PostgreSQL, Redis and Caddy;
its configuration, validation, lifecycle, TLS, secrets, backup and restore, upgrades, named
instances, and the read-only API user that KN uses.

Out of scope: building or patching InvenTree images, clustering, orchestration platforms
(Kubernetes, Swarm), managed databases, off-host backup transport, monitoring stacks, and
InvenTree's own application configuration beyond what the stack needs. These enter only as a
specified capability.

## Architecture

```text
make <target> -> scripts/itree.sh | scripts/itree-backup.sh
                   |  reads docker/defaults.env, .env, docker/versions.env
                   |  validates, writes ITREE_DATA_DIR/compose.env (mode 600)
                   v
                 docker compose (docker/docker-compose*.yml, docker/Caddyfile)
                   inventree-db, inventree-cache, inventree-server, inventree-worker, inventree-proxy
                   data: ITREE_DATA_DIR/volume (bind mounts only)
```

## Capabilities

### Pinned runtime

Every image is pinned by tag and digest in `docker/versions.env`; the Compose recipe and the
Caddyfile follow the upstream release of the pinned InvenTree tag. Boundary: vl-itree does not
choose InvenTree features or build images. Evaluation: the tests refuse an unpinned image and a
Caddyfile that differs from upstream outside marked blocks.

### Validated configuration

One defaults file, owner overrides in `.env`, credentials from the environment, and a rendered
runtime env. Containers run as `ITREE_UID:ITREE_GID` (default: the user who runs `make`; root is
refused) with `no-new-privileges`, so no setuid or file-capability binary of an image raises a
process of that user. Weak or placeholder passwords, a non-loopback bind with `http://`, port and URL
mismatches and unknown keys are refused or flagged before start. Evaluation: the launcher suite
covers each refusal and the accepted configurations.

### Stack lifecycle

`up` refuses a data volume with files of another owner and a Docker daemon that maps container
ids to other host ids (rootless, `userns-remap`), where the data cannot belong to the user, starts the stack, waits until every
container is healthy and collects the static files of the web UI; `check` starts nothing; `down`
keeps the data; named instances get their own project, containers and data. `verify` proves over
the site URL that a running instance serves its API at the pinned version and the web UI asset
named in its page, and exits non-zero when either fails: a healthy container does not prove
either. It needs `curl`, an optional host tool used by no other command, because the check must
speak HTTPS from the host with the operator's trust anchor. Boundary: one host, Docker Compose;
`verify` makes read-only, unauthenticated requests to this instance only, with no monitoring.
Evaluation: offline tests of the command sequence and its failure paths; on a throwaway instance,
`make verify` passes after a fresh `up` and a repeated `up` and fails with an emptied static
directory, and every process of every container runs as the host user; on a rootless and a
remapped daemon the starting commands refuse before anything is created.

### Network and TLS

Loopback by default; remote access only over HTTPS with Caddy's internal CA or an owner
certificate. Evaluation: tests of published ports, host lists and certificate mounts.

### Secrets

Secrets stay in `.env` (mode 600) and the data directory, are never printed, and the database
password can be rotated in place. Evaluation: tests that no output contains a dummy secret, and
the rotation procedure on a throwaway instance.

### Backup and restore

A backup holds the database, the secret key, the configuration, the CA and the assets, with
checksums; a restore brings back an instance whose API tokens still work. Boundary: copying
backups off the host is the owner's job. Evaluation: a restore of a fresh backup on a throwaway
instance, with an existing API token still accepted.

### Upgrade path

A pin change follows a documented procedure: offline backup, new pin, migrations through
`INVENTREE_AUTO_UPDATE`, verification of version and API. Releases of vl-itree carry notes that
say what an operator must do. Evaluation: the procedure on a throwaway instance reaches the
expected InvenTree version and API version.

### KN integration

A documented read-only API user and token for KN, and a stable release tag and commit that KN can
pin. Evaluation: KN's own checks against a vl-itree instance.

### Documentation integrity

The specification, the plan, the current-state pages and the task records agree, and every
relative link resolves. CI runs `make ci` on every pull request and push to `main`, without
containers, image pulls or secrets. Evaluation: `tests/test-repository.sh` checks links, the
registry, the plan structure and the CI workflow.

## Capability registry

Status is `planned` while the capability has no implementation, `shipped` when a current-state
page describes it. A shipped capability can still have open plan tasks. Row order is the
priority order of the plan.

| # | Capability | Status | Current state |
| --- | --- | --- | --- |
| 1 | `pinned-runtime` | shipped | [Pinned images](../pinned-images.md) |
| 2 | `validated-configuration` | shipped | [Configuration](../configuration.md) |
| 3 | `stack-lifecycle` | shipped | [Commands](../configuration.md#commands) |
| 4 | `network-tls` | shipped | [Network and TLS](../network-tls.md) |
| 5 | `secrets` | shipped | [Secrets](../secrets.md) |
| 6 | `backup-restore` | shipped | [Backup and restore](../backup-restore.md) |
| 7 | `upgrade-path` | shipped | [Upgrade](../upgrade.md) |
| 8 | `kn-integration` | shipped | [KN API user](../kn-api-user.md) |
| 9 | `documentation-integrity` | shipped | [Testing](../guide/testing.md) |

## Extending this specification

1. State the problem in operator terms.
2. Add or amend the capability section above, including what it does not do.
3. Declare the evaluation and what a valid negative result looks like.
4. Add or update the registry row (`planned` for a new capability).
5. Add plan tasks that serve it ([planning workflow](../guide/planning-workflow.md)).
6. Implement, document the behavior in its current-state page, and mark the row `shipped`.

When work shows that a capability has the wrong boundary, change its section instead of adding a
workaround the specification cannot explain.
