# Implementation Plan

Forward-only: this file lists work that remains. Available behavior belongs in
[current-state documentation](current.md), promises and evaluations in the
[specification](../design/spec.md), closed questions in the
[closed-research register](future-research.md).

Every task serves a capability of the [registry](../design/spec.md#capability-registry), and the
groups follow registry order in both lanes. Fields and statuses: [planning
workflow](../guide/planning-workflow.md#task-shape). `make plan-status` shows the counts and the
next task per lane.

## Agent Implementation Tasks

### Stack lifecycle -- `stack-lifecycle`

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

### Backup and restore -- `backup-restore`

#### restore-drill-evidence

The restore procedure is documented but has no recorded run against the current scripts, so an
owner cannot tell whether a 2.x backup restores an instance with working API tokens.

- Serves: `backup-restore` -- [Backup and restore](../design/spec.md#backup-and-restore)
- Agent status: RUN NEEDED
- Dependencies: a throwaway instance with its own data directory; no working-instance data.
- Outcome: a recorded drill shows that `make backup` followed by the documented restore brings
  back the database, the secret key and the CA, and that an API token issued before the backup
  is still accepted.
- Scope boundary: the documented procedure as written; fixes to it only where the drill fails.
  Off-host transport stays out of scope.
- Execution path: throwaway instance, `make up`, create a token, `make backup`, restore into a
  fresh data directory per [backup-restore.md](../backup-restore.md#restore), call the API with
  the token.
- Acceptance gates: the token call succeeds after the restore; the record holds the commands and
  results; the throwaway instance is removed; `make ci`.
- Documentation target: [Backup and restore](../backup-restore.md).

### Upgrade path -- `upgrade-path`

#### pre-release-audit-v2-1-0

Each planned task is accepted on its own, and [record 0004](records/0004-adhoc-release-audit.md)
audited the tree before they landed. Nobody has reviewed the combined tree that becomes 2.1.0, or
run the documented 2.0.0 to 2.1.0 upgrade that KN will follow on its existing instance.

- Serves: `upgrade-path` -- [Upgrade path](../design/spec.md#upgrade-path)
- Agent status: RUN NEEDED
- Requires: `live-instance-smoke-check`, `restore-drill-evidence`, `ci-workflow`
- Dependencies: a throwaway instance for the runs
  ([testing](../guide/testing.md#integration-checks-with-containers)); a worktree of tag `v2.0.0`.
- Outcome: a new audit record gives a go or no-go verdict for 2.1.0. It lists each finding with
  its severity and resolution, and it covers the full diff from `v2.0.0`: scripts, Compose
  deviations, pins, ownership, secrets handling, tests, the specification, the plan, the
  current-state pages and the release notes.
- Scope boundary: review the release, then fix only what blocks it. Every other finding goes to
  an open or new plan task. Optional tasks (`rootless-docker-ownership`) do not gate the verdict.
  No new capability, no pin change, no commit or tag.
- Execution path: `git diff v2.0.0` and a pass over the [AGENTS.md](../../AGENTS.md) rules;
  re-check the open findings of record 0004. Then run on one throwaway instance: start it from
  the `v2.0.0` worktree, write data and issue an API token, follow
  [From 2.0.0 to 2.1.0](../upgrade.md#from-200-to-210) with the working tree (if sudo is
  unavailable, run the `chown` from a container), then run `make verify`, `make backup`, and a
  call with the old token.
- Acceptance gates: no open finding of high severity; the upgraded instance passes `make verify`,
  the old token is accepted, and no foreign-owned file is under the data volume; the throwaway
  instance and the worktree are removed; `make ci`. The record holds the exact commands and
  results. If the verdict is no-go, the release task stays blocked and each blocker gets a plan
  task.
- Documentation target: [Release notes v2.1.0](../release-notes/v2.1.0.md) and a new record in
  [records](records/README.md).

### Documentation integrity -- `documentation-integrity`

#### ci-workflow

Checks run only on contributor machines; a pull request can merge without `make ci` having run.

- Serves: `documentation-integrity` -- [Documentation integrity](../design/spec.md#documentation-integrity)
- Agent status: CLEAR
- Dependencies: none.
- Outcome: GitHub Actions runs `make ci` on every pull request and on pushes to `main`.
- Scope boundary: the existing offline gate only; no container start, no image pull, no secrets.
- Execution path: `.github/workflows/ci.yml` (checkout, ShellCheck, `make ci`); add `.github` to
  the allowed root entries in `tests/test-repository.sh`.
- Acceptance gates: `make ci` passes locally; the workflow passes on the pull request that adds it
  (owner confirms the run).
- Documentation target: [Testing](../guide/testing.md).

## Human-Assisted Tasks

### Upgrade path -- `upgrade-path`

#### release-v2-1-0

The static-files fix ([record 0001](records/0001-adhoc-collect-static-files.md)), the data
ownership change ([record 0003](records/0003-adhoc-data-ownership.md)) and the agent workflow
([record 0002](records/0002-adhoc-agent-workflow-docs.md)) are in the working tree of branch
`vli-04-static`, not yet committed or released, so KN cannot pin them. The owner releases only
after the planned tasks above are done and the final audit (`pre-release-audit-v2-1-0`) says go.

- Serves: `upgrade-path` -- [Upgrade path](../design/spec.md#upgrade-path)
- Agent status: HUMAN-GATED
- Requires: `pre-release-audit-v2-1-0`
- Dependencies: owner review, commit and merge; push and release rights on GitHub.
- Outcome: tag `v2.1.0` on the merge commit and a published GitHub release with
  [the notes](../release-notes/v2.1.0.md); KN receives the tag and the full commit SHA and
  updates its instance once ([From 2.0.0 to 2.1.0](../upgrade.md#from-200-to-210)).
- Scope boundary: release only; the notes gain the results of the required tasks.
- Execution path: owner commits, merges, tags and publishes; an agent can report
  `git rev-parse v2.1.0^{commit}` afterwards.
- Acceptance gates: `make ci` on the merge commit; the release page exists and the tag resolves
  to the merge commit.
- Documentation target: [Release notes v2.1.0](../release-notes/v2.1.0.md).
