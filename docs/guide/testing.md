# Testing

How to check the scripts without touching a real instance.

Back to the [README](../../README.md).

## Offline test suite

```bash
make test        # tests/test-*.sh under the garbage guard (tests/run.sh)
make shell-lint  # bash -n and ShellCheck over scripts/ and tests/
make ci          # both; the release gate
```

The garbage guard `tests/run.sh` runs the suites with a private `TMPDIR` and
fails the run when anything is left behind: a file in that `TMPDIR` (reported,
then removed), or a Docker container, volume, network or image that did not
exist before (reported, not removed). The suites remove their throwaway copy
on every exit, also on Ctrl-C. `tests/test-guard.sh` checks that the guard
fails a leaky suite and passes a clean one.
The suites share the harness `tests/lib.sh`. They run in a throwaway copy of
the tracked files, with a `docker` shim on `PATH` that allows only
`compose version` and `compose config`; it reads the compose subcommand after
the global options, and `tests/test-layout.sh` checks that it refuses every
other call. The shim answers `docker info` itself (the security options of a
plain rootful daemon, or what a test writes) and never passes it to Docker. The copy uses the default project and container names, so the
shim is what keeps a test from reaching an instance on the same host. The
launcher suite also checks that every mount is a bind mount with
`create_host_path: false`. Compose versions write that setting differently in
`compose config --format json` (v5 writes `false` and leaves `true` out, older
releases the reverse), so the check first renders a two-mount sample with the
installed Compose and reads the configuration the same way; it fails when
`false` and `true` look alike. They start, stop and pull no
containers, and never read `.env` or the data directory of the checkout. All
passwords are dummy values generated per run. Expected default values are
read from `docker/defaults.env`, never repeated in the tests.

`tests/test-launcher.sh`:
- refusals: placeholder, `inventree`, a short password, a forbidden
  character, `ITREE_UID=0` (root), a non-numeric id, a weak admin password, a weak password from the environment, an
  invalid instance name, a bad or colliding database port, a non-loopback bind
  with `http://`, a port mismatch, a URL with a path, a missing TLS mode, an
  owner certificate inside the repository or for another host, unknown
  commands, and `--dev` with another command;
- accepted configurations: only the proxy publishes ports, on the default
  addresses; every image is pinned by digest; proxy and cache receive no
  credentials; the computed host, origin, cookie, database and cache
  settings; empty settings stay out of the runtime env; exported shell
  variables are ignored; `--dev` binds to loopback; owner TLS mounts are
  read-only; `INVENTREE_DB_HOST_PORT` publishes PostgreSQL on `127.0.0.1`
  only; the default instance keeps its project and container names, and
  `ITREE_INSTANCE` renames both; every container runs as the current user
  (`user:` for database, cache and proxy, a `setpriv` drop from root for
  server and worker), and `ITREE_UID`/`ITREE_GID` in `.env` change all
  five; every container runs with `no-new-privileges` and no overlay
  changes it; the server `command:` equals the pinned image command (read-only
  `docker image inspect`, skipped when the image is not local); every `VOLUME`
  of every pinned image is a mount target, so no start
  leaves an anonymous volume (read-only `docker image inspect`; skipped for
  images not in the local store).

`tests/test-layout.sh`:
- `make help` and `make check`; the launcher without a command prints help;
- `init`: mode 600, a random password that meets the policy and is never
  printed, every other line of `.env.example` kept; refused for an existing
  `.env` or an existing database;
- refusal of each vl-itree 1.x runtime file in the repository root;
- `ITREE_DATA_DIR` elsewhere moves the runtime env and the volume; an empty
  value or one inside `docker/` is refused;
- warnings for unknown and managed keys in `.env`; `INVENTREE_*` settings
  pass through.

`tests/test-up.sh` replaces the shim with a recording `docker` stub that is
used only by this suite. The stub never runs the real docker: it answers
`compose version`, `image inspect` and `compose config` itself, records
`compose up` and `compose exec` and answers them with exit codes the test
sets, answers `info` with the security options the test sets, and refuses
every other call. The suite checks:
- `up` runs `compose up -d --remove-orphans --wait`, then
  `compose exec -T --user <uid>:<gid> inventree-server invoke static --clear`, in this order and
  with no other start call; also with `--dev` and for a named instance
  (its own project and server container); the collection output stays
  hidden on success;
- a stack that does not become healthy stops `up` before the collection, and
  a failed collection stops `up`; both exit non-zero and name the step, and
  the latter shows the output and the retry command;
- `up`, `db-up`, `rotate-db-password` and a backup that has to start the database refuse a volume
  with files of another owner before any start call and name both fixes (the test sets
  `ITREE_UID` to another id, so no root-owned fixture is needed);
- `check`, `up` and `db-up` refuse a rootless and a remapped daemon (the stub answers
  `docker info` with the security options measured on each) before the volume is created, an
  image is inspected or a container started; so do `rotate-db-password` and a backup that has to
  start the database; an unreadable `docker info` does not block `up`;
- `check` makes no `up` or `exec` call;
- the stub refuses unknown calls.

`tests/test-verify.sh` puts a recording `curl` stub on `PATH`, used only by this suite: it
answers from a status and a body per request path that each test writes, or with a curl exit
code, and never reaches the network or the real curl. The `docker` shim stays on `PATH`, and
`verify` must make no docker call. The suite checks:
- a healthy instance passes and reports the top-level version of `GET /api/` (not a plugin's)
  and the bundle; every request goes to the site URL with `--connect-to` the published port,
  the exported CA, `--proto =https`, the timeout and `-q` (no `~/.curlrc`);
- a missing bundle (INVE-E1), a version other than the pin, an API error, a refused host name,
  an answer that is not InvenTree's and a page without the bundle each fail and say what to do;
  the other check still runs; a stopped worker is only a warning;
- a refused connection, a certificate that does not verify, a failed TLS handshake and a timeout
  stop at the first request;
- no request without an exported CA in TLS mode `internal`, an unreadable `CA_FILE`, or `curl`
  missing on the host; `CA_FILE` with an `http://` site URL is refused;
- `make verify CA_FILE=path`, a `0.0.0.0` or LAN bind address, `verify --dev` over plain HTTP,
  and owner TLS with the system trust store.

`tests/test-repository.sh`:
- the repository root holds only the expected tracked entries;
- defaults are written once: no `${VAR:-...}` fallback in the compose files,
  every compose variable is a default, a pin or a computed key, and
  `.env.example` names only settings of `docker/defaults.env`;
- the vendored Caddyfile matches upstream outside the marked blocks; every
  file is ASCII; no container name, in-container path or runtime file name is
  hardcoded outside `scripts/lib/config.sh`; every documentation link
  resolves (README, agent files and `docs/`);
- the CI workflow runs `make ci`, pins every action by its full commit SHA
  and reads no secret ([Continuous integration](#continuous-integration));
- the [capability registry](../design/spec.md#capability-registry), the
  [plan](../impl/plan.md) and the [records index](../impl/records/README.md) agree: valid
  statuses, shipped capabilities link a page, every plan task has the required fields, serves its
  registered group and fits its lane, groups follow registry order, required tasks precede
  optional ones, `Requires` names open tasks, and every record is indexed with the right next
  number ([planning workflow](planning-workflow.md#task-shape)).

## Continuous integration

GitHub Actions runs `make ci` on every pull request and on every push to
`main` (`.github/workflows/ci.yml`, job `make ci`, on `ubuntu-24.04`). It is
the same offline gate as on a contributor machine: no container start, no
image pull, no secret, a read-only repository token, and credentials are not
kept in the checkout. ShellCheck comes from the runner image (installed with
apt only if it is missing). The two launcher checks that read a pinned image
from the local store print `SKIP` there, because CI pulls no image; run
`make ci` on a host with the pinned images after a pin change. Actions are
pinned by commit SHA, never by a moving tag; to update one, take the commit
of its release tag and keep the version in the comment beside it. A failed
run blocks nothing by itself: requiring the check before a merge is a branch
protection setting of the repository owner.

## Integration checks with containers

Rotation, backup and the full HTTPS stack need real containers. Run them only
in a separate copy of the repository with its own `.env`, its own empty data
directory, a free set of ports and an `ITREE_INSTANCE` name
([configuration.md](../configuration.md#instances)), so the test stack never
shares containers or data with a working instance. Never run them against the
working instance's data. Remove the test stack with `make down` in its copy;
the copy's data directory can then be deleted with a plain `rm -rf`: every
container runs as the user who started it
([data ownership](../configuration.md#data-ownership)).
