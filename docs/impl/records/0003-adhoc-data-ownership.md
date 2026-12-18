# 0003 adhoc data-ownership

Status: accepted (ships in 2.1.0; release: [record 0011](0011-upgrade-path-release-v2-1-0.md))

## Work contract

Direct request: Docker Compose created entries in the data directory owned by root and by other
users (uid 999), which makes them hard for the current user to manage. Every artifact must belong
to the user who starts the containers. The owner does not need old data and prefers the simple
path (delete old artifacts) over migration machinery.

## Implementation and decisions

- `ITREE_UID`/`ITREE_GID` (empty: `id -u`/`id -g`); root and non-numeric ids refused
  (`scripts/lib/ownership.sh`, `render_owner`).
- PostgreSQL, Redis, Caddy: `user:`. The official images accept an arbitrary user when their data
  directory belongs to it; Caddy already has `skip_install_trust`.
- InvenTree 1.7.6 installs its packages with `pip --user` into `/root/.local` behind a 0700
  `/root`; as another user `gunicorn` fails with "Permission denied" (exit 126, seen on the
  throwaway instance). Server and worker therefore start as root, `chmod o+x /root` in the
  container layer, and `setpriv --reuid --regid --clear-groups` before `init.sh`, with
  `HOME=/tmp` (init.sh writes a git config) and `PYTHONUSERBASE=/root/.local`. The entrypoint
  override clears the image CMD, so the server command repeats it. Healthchecks still run as root
  and write nothing to the volume; the static collection runs with `exec --user`.
- A first version adopted old data automatically (stop the instance, `chown -R` in a one-shot
  container). It worked on the throwaway instance but was dropped at the owner's request for the
  simpler rule: refuse foreign-owned data and print the `chown` and `rm` commands.
- Plugin installs with pip need `INVENTREE_PY_ENV` (documented, not built in).
- Not checked: HTTP or HTTPS ports below 1024 with Caddy as a non-root user. Docker 20.10 and
  later allow them inside containers (`net.ipv4.ip_unprivileged_port_start=0`), and the Caddy
  binary has `cap_net_bind_service`.

## Acceptance evidence

- `make ci` passes; `tests/test-launcher.sh` 50 passed, `tests/test-up.sh` 10 passed. With the
  check removed from `cmd_up`, the refusal test fails.
- Throwaway instance `vli-own-test` (own copy, ports 38080/38443):
  - started with the 2.0.x code: the volume showed root- and 999-owned entries, as reported;
  - new code: all five containers healthy; `docker top` shows every process as the host user;
  - `make down`, `rm -rf .data/volume` without sudo, fresh `make up`: 0 entries of another owner
    under `.data`; UI asset `index-*.js` 200 and `GET /api/` 1.7.6/570 over HTTPS;
  - `make backup` (files 1000:1000) and `make rotate-db-password` succeed, stack healthy;
  - a root-owned file planted from a container makes `make up` refuse with both fixes;
  - removed with `make down` and a plain `rm -rf`.

## Handoff

Owner: review; for the working instance in this checkout run `make down` and then either
`sudo rm -rf .data/volume` (fresh) or `sudo chown -R "$(id -u):$(id -g)" .data/volume` (keep)
before `make up`. The owner chose to release it as 2.1.0 together with record 0001, after the
planned tasks (plan task `release-v2-1-0`). Audit follow-ups: record 0004.
