# 0005 stack-lifecycle live-instance-smoke-check

Status: accepted

## Work contract

```markdown
#### live-instance-smoke-check

API-only checks pass on an instance whose web UI is broken (2.0.0 shipped with no static files).
An operator has no single command that proves a running instance serves both its API and its web
UI over the site URL.

- Serves: `stack-lifecycle` -- [Stack lifecycle](../design/spec.md#stack-lifecycle)
- Agent status: RUN NEEDED
- Dependencies: a throwaway instance for acceptance
  ([testing](../guide/testing.md#integration-checks-with-containers)).
- Outcome: `make verify` reports the InvenTree and API versions from `GET /api/` and the status
  of the `index-*.js` asset named in the page, over HTTPS with the exported CA, and exits non-zero
  when either fails.
- Scope boundary: read-only HTTP checks of this instance only; no login, no data access, no
  monitoring daemon.
- Execution path: a `verify` command in `scripts/itree.sh` (or a small `scripts/lib/` helper),
  a target in `make/stack.mk`, offline tests with a recording stub in `tests/`.
- Acceptance gates: offline tests for the success and each failure path; on a throwaway instance
  `make verify` passes after `make up` and fails with the static directory emptied; `make ci`.
- Documentation target: [Commands](../configuration.md#commands).
```

## Implementation and decisions

- `scripts/lib/verify.sh` (new, loaded by `scripts/itree.sh`): `verify [--dev] [CA_FILE]`;
  targets `make verify [CA_FILE=...]` and `make verify-dev` in `make/stack.mk`. Constants
  `ITREE_VERIFY_TIMEOUT`, `ITREE_VERIFY_API_PATH`, `ITREE_VERIFY_WEB_PATH`,
  `ITREE_VERIFY_ASSET_PATTERN` in `scripts/lib/config.sh`. `scripts/itree.sh` grows by 12 lines
  only (usage, dispatch).
- **curl as an optional host tool.** The check has to speak HTTPS from the host with the
  operator's trust anchor; bash cannot, and running it inside a container would neither use the
  host's view nor the exported CA. curl is needed only by `verify`, which refuses with a clear
  message without it. Reason recorded in the specification (Stack lifecycle) and in `AGENTS.md`.
- **Published port, site host name.** curl uses `--connect-to site_host:port:bind_addr:port`
  (`0.0.0.0` means loopback), so the check reaches this instance's proxy whatever the site host
  resolves to, and still verifies the certificate for the site host. DNS is the client's concern
  and stays out of scope. `-q` ignores `~/.curlrc`; `--proto` pins the scheme; no cookies, no
  login, nothing written.
- **Asset discovery.** The live instance showed that `/web/` is rendered from the image and names
  `/static/web/assets/index-*.js` even with an empty static directory; the asset then returns
  404. That is the check that separates a working UI from INVE-E1.
- **Beyond the outcome (improvements):** the API version must equal the pinned `INVENTREE_TAG`
  (catches a container of an earlier pin); a stopped background worker (`worker_running: false`)
  is a warning; HTTP 400 and 502-504 get specific hints; transport failures (refused, timeout,
  certificate, TLS handshake) stop at once with their own hint, while HTTP failures of one check
  still let the other run; `verify --dev` checks the plain HTTP URL that `up --dev` serves.
- **Bug found by the live run and fixed:** the first parser took the last `"version"` of the
  `/api/` answer, which belongs to a plugin (`1.0.0`), and reported a pin mismatch. The JSON is now
  flattened (nested arrays and objects replaced by `null`) before top-level keys are read; text
  only, python3 stays optional. Regression case: the healthy-path test body has plugin versions
  after the top-level one; it fails without the fix (checked by reverting the function).
- **Hint split found by the live run:** HTTPS against a stack started with `up-dev` fails in the
  handshake (curl 35), not in certificate verification; it now points to `make verify-dev`
  instead of `make export-ca`.

## Acceptance evidence

Offline: `tests/test-verify.sh` 28 passed (healthy path and curl arguments, each HTTP failure,
each transport failure, refusals before any request, CA_FILE, bind addresses, `--dev`, owner
TLS, the stub itself). `make ci` passes: guard 2, launcher 51, layout 22, repository 10, up 11,
verify 28; no files or Docker objects left.

Throwaway instance `vli-verify` (own copy under the session scratchpad, empty data directory at
the start, ports 28180/28543, TLS internal, CA exported with `make export-ca`):

| Step | Command | Result |
| --- | --- | --- |
| Fresh start | `make up` on an empty data directory | healthy, static collected |
| After `make up` | `make verify` | exit 0: `InvenTree 1.7.6 (the pin), API version 570`; `/static/web/assets/index-IgIktkoT.js (HTTP 200, 1123408 bytes)` |
| Repeated `up` | `make up; make verify` | exit 0, same lines |
| Emptied static | `find .data/volume/static -mindepth 1 -delete; make verify` | exit 1 (make 2): API OK, `Web UI (/web/): ... returned HTTP 404 (0 bytes)`, hint `Run make up` |
| Repair | `make up; make verify` | exit 0 |
| Foreign CA | `make verify CA_FILE=<self-signed other CA>` | exit 1: `certificate of localhost does not verify (curl exit 60)` |
| Missing CA file | `scripts/itree.sh verify <missing path>` | exit 1, nothing requested |
| Non-resolving host | site URL `https://vli-verify.invalid:28543`, `make up; make verify` | exit 0 (connects to 127.0.0.1:28543, certificate for the site host) |
| Stopped stack | `make down; scripts/itree.sh verify` | exit 1: `cannot connect to 127.0.0.1:28543` |
| Dev stack | `make up-dev; make verify-dev` | exit 0 over `http://localhost:28180`; `verify` against it: exit 1, TLS handshake hint to `make verify-dev` |
| Ownership | `find .data/volume ! -user $(id -u) \| wc -l` | 0 |

The earlier runs in this table used intermediate versions of `verify.sh`; the final code was
re-run for the fresh-start line's follow-ups (after `up`, repeated `up`, emptied static, repair)
and passed as shown. A final wipe and fresh start of the throwaway data directory was not
repeated (the permission check of the session declined the `rm -rf`); the first start of the
instance was on an empty data directory. Removed afterwards: `make down` in the copy (no
`vli-verify` container or network left), then the copy and its data directory were deleted with a
plain `rm -rf` (0 foreign-owned files).

## Handoff

- Plan counts before: Agent Implementation Tasks 5 (CLEAR 1, RUN NEEDED 4), Human-Assisted 1
  (HUMAN-GATED 1). After: Agent Implementation Tasks 4 (CLEAR 1, RUN NEEDED 3), Human-Assisted 1.
- `pre-release-audit-v2-1-0` no longer waits on this task; the audit runs `make verify` in its
  upgrade drill.
- Owner actions: review, commit, and later release with `release-v2-1-0`.
