# 0006 stack-lifecycle rootless-docker-ownership

Status: accepted (refusal implemented; support closed negative in the
[closed-research register](../future-research.md))

## Work contract

```markdown
#### rootless-docker-ownership (optional)

With rootless Docker or `userns-remap`, container ids map to subordinate host ids, so running the
containers as `ITREE_UID:ITREE_GID` gives the data to a subordinate id instead of the user (there,
container root already maps to the user). vl-itree does not detect this setup.

- Serves: `stack-lifecycle` -- [Stack lifecycle](../design/spec.md#stack-lifecycle)
- Agent status: RUN NEEDED
- Research: yes
- Dependencies: a host or VM with rootless Docker; not available on the current build host.
- Outcome: either the launcher detects rootless or remapped Docker and picks ids that give the
  data to the user, or it refuses that setup with a clear message; a negative result documents
  why neither is safe.
- Scope boundary: detection through `docker info` and the id choice only; no change for rootful
  Docker.
- Execution path: `scripts/lib/ownership.sh`, offline tests with a stubbed `docker info`, a run on
  a rootless host.
- Acceptance gates: offline tests; on a rootless host a fresh `make up` leaves only files of the
  user under the data volume; `make ci`.
- Documentation target: [Data ownership](../configuration.md#data-ownership).
```

## Implementation and decisions

**Test hosts without changing the build host.** The build host has the rootless extras and
subordinate id ranges but no `newuidmap`/`newgidmap` (package `uidmap`), and the system daemon
must not be reconfigured. Both setups ran instead in throwaway privileged containers:
`docker:29-dind-rootless` (`docker@sha256:e56c5ebc87cf108b571f65b11955793eeeda593c7ef40565e368a222c28f9ad9`,
rootless dockerd as uid 1000, subordinate range 100000:65536) and `docker:29-dind` with
`--userns-remap=default` (`docker@sha256:13e787938caa6db4659ffe840640dddf1c406e2cff139d315df75c3407345ca5`,
dockremap range 165536:65536, operator uid 1000 in the container). Docker 29.10.2, Compose 5.8.1.

**Measurements** (alpine 3.21 writing to a bind mount owned by the user, mode 755):

| Daemon | Container user | Result on the host |
| --- | --- | --- |
| rootless | 1000:1000 | Permission denied (container 1000 is host 100999) |
| rootless | 0:0 | file of 1000:1000 (the user) |
| rootless | 1000:1000, directory mode 777 | file of 100999:100999 |
| userns-remap | 1000:1000 | Permission denied |
| userns-remap | 0:0 | Permission denied (container 0 is host 165536) |
| userns-remap | 1000:1000, directory mode 777 | file of 166536:166536 |
| userns-remap | 1000:1000 with `--userns=host` | file of 1000:1000 |

PostgreSQL (pinned `postgres:17.12` digest) under rootless Docker: the server as container root
stops with `"root" execution of the PostgreSQL server is not permitted.`; the image entry point
started as root creates `pgdb` as host `100998:1000` (its own user 999, a subordinate id).

**Decision: detect and refuse both.**
- Rootless: the only id that maps to the user is container root, and PostgreSQL cannot use it,
  so no id choice gives the whole volume to the user. A database directory of a subordinate id
  would break the ownership check, backups of that directory and the "no sudo" promise.
- userns-remap: no container id maps to the user. Opting every service out with
  `userns_mode: host` works (measured) but silently undoes the isolation the owner configured, and
  would run the server and worker briefly as real root; refused by design.
- `itree_docker_userns` reads `docker info --format '{{json .SecurityOptions}}'` (`name=rootless`,
  `name=userns`, measured on both daemons); it follows `DOCKER_HOST` and the Docker context, like
  compose. When `docker info` fails the check is skipped: the start that follows fails on its own.
- `itree_require_plain_ids` refuses with the cause and the remedy, and is called by `check`, `up`
  and `db-up` right after the configuration is rendered (before the volume is created and before
  images are pulled), and by `rotate-db-password` and a backup that has to start the database.
- Before the change, on both daemons, `make db-up` (current code, fresh copy) left the database
  container restart-looping on `mkdir: cannot create directory '/var/lib/postgresql/data/pgdb':
  Permission denied` and failed after the health timeout with only `container vli-ns-db is
  unhealthy`; a second `make db-up` failed the same way.
- Tests: the shared `docker` shim (`tests/lib.sh`) answers `docker info` itself (a plain daemon,
  or what a test writes) and never passes it to Docker; the `tests/test-up.sh` stub answers it
  with the measured options of each daemon.

## Acceptance evidence

- Offline: `tests/test-up.sh` 20 passed, of which 9 are new: `check`, `up`, `db-up` refuse each
  daemon before the volume is created, an image is inspected or a container started (6);
  `rotate-db-password` and a backup refuse userns-remap (2); an unreadable `docker info` does not
  block `up` (1). With the check disabled, 8 of them fail (the last one passes either way).
  `tests/test-layout.sh` checks the shim's `info` answer. `make ci` passes.
- Rootless daemon, fixed code, fresh copy with its own `.env` and data directory: `make check`,
  `make up`, `make db-up` each exit 2 with
  `ERROR: the Docker daemon runs rootless, which vl-itree does not support. Nothing was created or started.`
  and the PostgreSQL reason; `rotate-db-password` and `backup` stop earlier (no database
  directory). Afterwards the data directory holds only the runtime env `compose.env` (no volume),
  and no container of the instance exists. The acceptance gate "a fresh `make up` leaves only
  files of the user under the data volume" holds: no volume is created at all.
- userns-remap daemon, same steps: the same exits with
  `ERROR: the Docker daemon runs with userns-remap, ...` (the run showed the earlier wording
  "runs with rootless" for the rootless daemon, fixed after the run; the offline test checks the
  final wording).
- Rootful host daemon (no change for rootful Docker): throwaway `vli-rootful` (own copy, ports
  28180/28543): `make check` OK, `make up`, `make verify` passed (InvenTree 1.7.6, API 570, bundle
  HTTP 200), 0 foreign-owned entries under the volume, a repeated `make up` OK.
- Removed afterwards: `make down` and the copy of `vli-rootful`; both daemon containers with their
  anonymous volumes (`docker rm -f -v`); the two `docker:29-dind*` images. No `vli-` container or
  network left.

## Handoff

- Plan counts before: Agent Implementation Tasks 4 (CLEAR 1, RUN NEEDED 3), Human-Assisted 1
  (HUMAN-GATED 1). After: Agent Implementation Tasks 3 (CLEAR 1, RUN NEEDED 2), Human-Assisted 1.
- Closed-research register: `rootless-docker-ownership` (support for either setup).
- Owner actions: review and commit with the 2.1.0 working tree.
