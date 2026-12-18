# 0012 adhoc ci-create-host-path

Status: accepted (a passing run on GitHub is the open CI gate of
[record 0011](0011-upgrade-path-release-v2-1-0.md))

## Work contract

Direct request of 2026-12-18: "test failed in github env, please fix", with the log of the first
CI run on GitHub (branch head then `456a737`). `make ci` failed in `tests/test-launcher.sh`,
48 passed and 2 failed; every other suite passed:

- `FAIL  mounts whose missing source Docker would create:` listed all ten mounts of the five
  services, although each one sets `create_host_path: false`.
- `FAIL  owner TLS mode (exit 0)`: `check` succeeded and both certificate mounts were read-only;
  the check failed only because it calls the same mount test.

The same `make ci` passed on the owner's host. Scope: make the check right on both, without
weakening it; no change to the compose files, the scripts or the pins.

## Implementation and decisions

- **Cause.** `creatable_mounts` (`tests/lib.sh`) read `docker compose config --format json` and
  took a bind mount without a `create_host_path` value as `true`, the Docker default. Compose
  v5.8.1 (this host) writes `"bind": {"create_host_path": false}` for `false` and `"bind": {}`
  for `true`. The Compose of the runner did not write the `false` value: every mount came out as
  creatable. The same empty field therefore means `true` on one version and `false` on the other,
  so no fixed reading is right on both.
- **Fix.** `bind_renderings` renders a two-mount sample (`create_host_path` `false` and `true`)
  with the installed Compose, once per run, and `creatable_mounts` compares the
  `create_host_path` part of each mount's `bind` field with the rendering of `false`; other keys
  (such as `selinux: z`) do not matter. The output follows from the value Compose read, so a
  mount rendered like `false` behaves like `false`, and a bind mount without the setting
  (rendered with no `bind` field) still counts as creatable. The check fails with a `-` line when
  `false` and `true` render alike or when it cannot read the configuration or the sample; before,
  an unreadable configuration printed nothing and passed.
- **Regression case.** `tests/test-launcher.sh` feeds the filter a sample configuration in both
  renderings (v5 and older), the undecidable rendering, and an empty configuration.
- **Not done.** No older Compose ran on this host; the runner's version is printed by the CI step
  "Host tools", not in the pasted log. The next run on GitHub confirms the fix there.
- Documentation: [testing](../../guide/testing.md) says how the mount check reads the setting.

## Acceptance evidence

| Check | Result |
| --- | --- |
| Rendering on this host (Compose v5.8.1) | `{"false": {"create_host_path": false}, "true": {}}` |
| `bash tests/run.sh tests/test-launcher.sh` | 53 passed (52 before, plus the new case); the mount check and the owner TLS check pass |
| New test against the old `tests/lib.sh` (a `git archive HEAD` copy with the new test file) | `FAIL  the mount check misreads one way Compose writes create_host_path`; 52 passed, 1 failed |
| The real configuration converted to the older rendering (`create_host_path: false` removed from each `bind` field) | old helper: 10 mounts flagged, the list of the CI log; fixed helper with the older sample rendering: none; the database data mount set to `true`: only that mount flagged |
| `make ci` | passes (see Handoff) |

## Handoff

- Owner actions: review and commit, push to `vli-04-static`; the pull request runs CI again. In
  the launcher suite, look for
  `PASS  every mount is a bind mount that Docker never creates (create_host_path: false)` and
  `PASS  the mount check reads create_host_path as Compose v5 and older releases write it, ...`.
- If the mount check fails with `- this Compose writes create_host_path false like true`, the
  runner's Compose cannot show the setting at all; send the output of the "Host tools" step.
- Plan counts unchanged: Agent Implementation Tasks 0, Human-Assisted Tasks 0.
- `make ci` passes on this host: guard 2, launcher 53, layout 23, repository 11, up 21, verify 28;
  no files or Docker objects left. `git diff --check` clean.
