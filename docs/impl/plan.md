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

### Validated configuration -- `validated-configuration`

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

## Human-Assisted Tasks

### Upgrade path -- `upgrade-path`

#### release-v2-1-0

The 2.1.0 changes are committed on branch `vli-04-static` and pushed, except the CI workflow and
the audit fixes ([record 0008](records/0008-documentation-integrity-ci-workflow.md),
[record 0009](records/0009-upgrade-path-pre-release-audit-v2-1-0.md)), which wait in the working
tree for owner review. Nothing is merged, tagged or released, so KN cannot pin 2.1.0. The release
audit (record 0009) says go. The CI workflow has not run on GitHub yet.

- Serves: `upgrade-path` -- [Upgrade path](../design/spec.md#upgrade-path)
- Agent status: HUMAN-GATED
- Dependencies: owner review and commit of the working tree; a pull request from
  `vli-04-static` to `main`; push and release rights on GitHub.
- Outcome: tag `v2.1.0` on the merge commit and a published GitHub release with
  [the notes](../release-notes/v2.1.0.md); KN receives the tag and the full commit SHA and
  updates its instance once ([From 2.0.0 to 2.1.0](../upgrade.md#from-200-to-210)).
- Scope boundary: release only. If the CI run fails, the fix becomes an agent task before the
  merge; the reviewed tree does not change otherwise.
- Execution path: owner commits, opens the pull request (the first run of
  `.github/workflows/ci.yml`), merges, tags and publishes; an agent can report
  `git rev-parse v2.1.0^{commit}` afterwards.
- Acceptance gates: the `make ci` workflow passes on the pull request (the open gate of record
  0008) and on the merge commit; the release page exists and the tag resolves to the merge
  commit.
- Documentation target: [Release notes v2.1.0](../release-notes/v2.1.0.md).
