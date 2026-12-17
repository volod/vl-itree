# Testing

How to check the scripts without touching a real instance.

Back to the [README](../README.md).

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
other call. The copy uses the default project and container names, so the
shim is what keeps a test from reaching an instance on the same host. The
launcher suite also checks that every mount is a bind mount with
`create_host_path: false`. They start, stop and pull no
containers, and never read `.env` or the data directory of the checkout. All
passwords are dummy values generated per run. Expected default values are
read from `docker/defaults.env`, never repeated in the tests.

`tests/test-launcher.sh`:
- refusals: placeholder, `inventree`, a short password, a forbidden
  character, a weak admin password, a weak password from the environment, an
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
  `ITREE_INSTANCE` renames both; every `VOLUME` of every pinned image is a
  mount target, so no start leaves an anonymous volume (read-only
  `docker image inspect`; skipped for images not in the local store).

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

`tests/test-repository.sh`:
- the repository root holds only the expected tracked entries;
- defaults are written once: no `${VAR:-...}` fallback in the compose files,
  every compose variable is a default, a pin or a computed key, and
  `.env.example` names only settings of `docker/defaults.env`;
- the vendored Caddyfile matches upstream outside the marked blocks; every
  file is ASCII; no container name, in-container path or runtime file name is
  hardcoded outside `scripts/lib/config.sh`; every documentation link
  resolves.

## Integration checks with containers

Rotation, backup and the full HTTPS stack need real containers. Run them only
in a separate copy of the repository with its own `.env`, its own empty data
directory, a free set of ports and an `ITREE_INSTANCE` name
([configuration.md](configuration.md#instances)), so the test stack never
shares containers or data with a working instance. Never run them against the
working instance's data. Remove the test stack with `make down` in its copy;
the copy's data directory can then be deleted (its `volume/pgdb/` is owned by
the container's postgres user: remove it with `sudo` or from a container).
