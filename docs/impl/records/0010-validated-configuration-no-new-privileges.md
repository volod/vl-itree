# 0010 validated-configuration no-new-privileges

Status: accepted (ships in 2.1.0; release: [record 0011](0011-upgrade-path-release-v2-1-0.md))

## Work contract

```markdown
#### no-new-privileges (optional)

Every container process runs as `ITREE_UID:ITREE_GID`, but the InvenTree and PostgreSQL images
ship setuid-root binaries (`su`, `mount`, `passwd`, `chsh` and others;
[record 0009](records/0009-upgrade-path-pre-release-audit-v2-1-0.md)). Nothing stops a process of
the container user from executing one. Root has no password in these images, so no path back to
root inside a container is known, but the stack does not forbid it either.

- Serves: `validated-configuration` -- [Validated configuration](../design/spec.md#validated-configuration)
- Agent status: RUN NEEDED
- Dependencies: a throwaway instance
  ([testing](../guide/testing.md#integration-checks-with-containers)).
- Outcome: every service runs with `security_opt: no-new-privileges:true`, so a setuid or
  file-capability binary grants nothing; or the record says which service cannot, and why.
- Scope boundary: that option in `docker/docker-compose.yml`, listed as a deviation in its
  header, and its test; no capability, seccomp or AppArmor tuning, no image change.
- Execution path: `docker/docker-compose.yml`; `tests/test-launcher.sh` (every service sets the
  option); a throwaway instance.
- Acceptance gates: the offline test fails without the option; on a throwaway instance
  `make up`, `make verify`, `make backup` and `make rotate-db-password` pass, also with an HTTPS
  port below 1024 (Caddy no longer gets its file capability), and `su` as the container user
  fails; `make ci`.
- Documentation target: [Data ownership](../configuration.md#data-ownership).
```

Links in the block are as written in the plan (relative to `docs/impl/`).

## Implementation and decisions

- `docker/docker-compose.yml`: `security_opt: [no-new-privileges:true]` on all five services
  (next to `user:` for database, cache and proxy; after `container_name` for server and worker),
  one line per service like `user:`, no YAML anchor. Listed as a deviation in the file header.
- `tests/test-launcher.sh`: every service of the rendered configuration carries the option, and
  no overlay (`docker-compose.*.yml`) sets `security_opt`.
- **The plan's `su` gate does not discriminate.** Measured in one-off containers of the pinned
  PostgreSQL image as uid 1000 (`--network none`), with and without the option: `su -c id root`,
  `mount -t tmpfs`, `umount`, `newgrp`, `chfn` and `gpasswd` print the same refusal either way
  (`su: Authentication failure`, `must be superuser to use mount`, ...): these programs refuse a
  non-root caller on their own, and root has no password. The evidence that does discriminate is
  the state of a setuid process: a `su` started by the container user, read from
  `/proc/<pid>/status` while it waits for a password. Without the option it runs as
  `Uid 1000 0 0 0` with `CapEff 00000000a80425fb` (Docker's default set, that is root inside the
  container); with it, `Uid 1000 1000 1000 1000`, `CapEff 0`. The gate was still run as written.
- **Caddy.** `/usr/bin/caddy` has `cap_net_bind_service=p` (permitted, no effective bit). Its
  main process keeps that permitted bit with the option too (`CapPrm 0x400`, `CapEff 0`, as
  before): Docker starts the process with a permitted set that already holds it, so it is not a
  new privilege. A Caddy that the container user starts later gets nothing (`CapPrm 0`, measured
  in the proxy container). Caddy needs none of it: Docker lets every process of a container bind
  ports below 1024 (`net.ipv4.ip_unprivileged_port_start=0`). Dropping the capability would be
  capability tuning, out of scope; not done.
- `no-new-privileges` only forbids gains: the root-to-user drop of server and worker (`setpriv`)
  works, and a `docker exec` without `-u` into them is still root (documented).
- Documentation: Data ownership (new bullet), Testing (launcher list), the specification
  (Validated configuration), `AGENTS.md` (the container rule, enforced by the new test), release
  notes 2.1.0 (summary, change, tests). The compose header comment says "nothing new" rather
  than "nothing", because of the Caddy case above.

## Acceptance evidence

Offline: `tests/test-launcher.sh` 52 passed (1 new). In a scratch copy the new check fails with
the option removed from the worker (51 passed, 1 failed: `missing for: inventree-worker`), with
every option removed, that is the tree before the change (fails), and with an overlay that sets
`security_opt` (fails). `make ci` passes (handoff).

Throwaway instance `vli-nnp`: its own copy of the tree under the session scratchpad, its own
`.env` (`make init`, random database password), an empty data directory, ports 28580/28943,
TLS `internal`. Docker 29.10.2, Compose 5.8.1, host user 1000:1000; all pinned images local.
A measurement script in the scratchpad (`nnp-measure.sh`, removed afterwards) read, per container, the uid and `NoNewPrivs` of every process,
the `su` probe above (database as its user, server and worker with `docker exec -u 1000:1000`),
Caddy's capabilities and `HostConfig.SecurityOpt`.

| Step | Command | Result |
| --- | --- | --- |
| Before (tree without the option) | `make up` on the empty data directory; `make export-ca`; `make verify` | exit 0 in 71 s; passed (1.7.6, API 570, bundle 200) |
| Before: measure | the measurement script | `NoNewPrivs` 0 in every process; `su` in database, server and worker: `Uid 1000 0 0 0`, `CapEff 00000000a80425fb`; Caddy `CapPrm 0x400`; `SecurityOpt` null |
| After | the changed compose file copied in; `make up` | exit 0 in 49 s; all five containers recreated; static files collected |
| After: measure | `make verify`; the measurement script | passed; `NoNewPrivs` 1 in every process of all five containers (the uid-0 process in server and worker is the measuring `docker exec` shell); main processes 1000:1000 (`docker top`); `su`: `Uid 1000 1000 1000 1000`, `CapEff 0`; Caddy PID 1 `CapPrm 0x400` (unchanged), a second Caddy started by the user `CapPrm 0`; `SecurityOpt ["no-new-privileges:true"]` on all five |
| Backup | `make backup`; `make verify` | exit 0; five files of 1000:1000, mode 600, `sha256sum -c` 4 x OK, keys `secret_key.txt config.yaml oidc.pem plugins.txt caddy/data/`; passed |
| Rotation | `make rotate-db-password`; `make verify` | exit 0, the new password does not occur in the output; passed; 0 foreign entries under `.data` |
| Ports below 1024 | ports 880/844 and site URL `https://localhost:844` in `.env`; `make up`; `make verify`; `http://127.0.0.1:880/api/` | exit 0; passed; 308 to `https://localhost:844/api/`; Caddy PID 1 `NoNewPrivs 1`. Original ports again: `make up`, `make verify` passed |
| Plan gate | `docker exec -u 1000:1000 vli-nnp-server su -c id root`; the same in the database container | `su: Authentication failure`, exit 1 (both; the same without the option, see above) |
| Manual exec | `docker exec -u 1000:1000 vli-nnp-server invoke static --clear` | exit 0; 0 foreign entries |
| Fresh start with the option | `make down`; `rm -rf .data/volume .data/root-ca.crt`; `make up`; `make export-ca`; `make verify` | exit 0 in 82 s (initdb ran, new CA); passed; every entry of the volume 1000:1000, 0 foreign; `NoNewPrivs` 1 everywhere; `su` stays uid 1000 |
| Removal | `make down`; `rm -rf` of the copy | 0 foreign entries before; no `vli-nnp` container, network or volume left |

The run covers both an existing volume (containers recreated with the option over data written
without it, as on an instance that upgrades) and a fresh start.

## Handoff

- Plan counts before: Agent Implementation Tasks 1 (RUN NEEDED 1), Human-Assisted 1
  (HUMAN-GATED 1). After: Agent Implementation Tasks 0, Human-Assisted 1 (HUMAN-GATED 1,
  `release-v2-1-0`).
- `make ci` passes: guard 2, launcher 52, layout 23, repository 11, up 21, verify 28; no files or
  Docker objects left. `git diff --check` clean.
- Registry: `validated-configuration` stays `shipped`; its section names the option.
- This change came after the release audit (record 0009); the release task says so.
- Owner actions: review and commit; then `release-v2-1-0` (pull request with the first CI run,
  merge, tag, release).
