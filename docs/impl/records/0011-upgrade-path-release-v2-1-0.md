# 0011 upgrade-path release-v2-1-0

Status: open (with the owner: the acceptance gates, the merge, the tag and the release)

## Work contract

```markdown
#### release-v2-1-0

The 2.1.0 changes, with the CI workflow and the release audit
([record 0008](records/0008-documentation-integrity-ci-workflow.md),
[record 0009](records/0009-upgrade-path-pre-release-audit-v2-1-0.md)), are committed and pushed on
branch `vli-04-static`. The `no-new-privileges` hardening
([record 0010](records/0010-validated-configuration-no-new-privileges.md)) came after the audit,
with its own throwaway-instance run, and waits in the working tree for owner review. Nothing is
merged, tagged or released, so KN cannot pin 2.1.0. The audit says go. The CI workflow has not
run on GitHub yet: it starts with the pull request.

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
```

On 2026-12-18 the owner asked to update the release notes, remove this task from the plan, and
then check the acceptance gates and release 2.1.0 themselves, with no open task in the plan. This
record keeps the task, its gates and the state at the handoff.

## Implementation and decisions

- Release notes 2.1.0: the summary names the CI gate. The upgrade section says what record 0009
  did not cover: `no-new-privileges` came after it and was checked on an existing volume and on a
  fresh start in record 0010.
- README: the entry of the 2.1.0 notes names `no-new-privileges`.
- Records 0001 to 0004, 0009 and 0010 had the status "release pending: `release-v2-1-0`", and
  record 0008 named the first CI run an open gate of that task. That wording turns false at the
  release and names a task the plan no longer holds. Their status now says that they ship in 2.1.0
  and points here; their evidence is unchanged.
- The plan holds no task in either lane. The task id stays in the records index.
- No script, test, compose file or pin changed.

## Acceptance evidence

State at the handoff (agent side):

| Check | Result |
| --- | --- |
| Branch | `vli-04-static` at `159f3799e4cf68fac8580c5bbdedc81424e2021b` (record 0010), equal to `origin/vli-04-static`; `origin/main` at `d94ec750a74c3744566b1589e4b1592999816ed7`; the only tag is `v2.0.0` |
| This change | documentation only: release notes, README, plan, records; not committed |
| `make ci` on the tree with this change | passes (see Handoff) |
| Release audit | go ([record 0009](0009-upgrade-path-pre-release-audit-v2-1-0.md)); the later `no-new-privileges` change has its own throwaway-instance run ([record 0010](0010-validated-configuration-no-new-privileges.md)) |

Gates still open, for the owner (no `gh` CLI on the agent host):

| Gate | Check |
| --- | --- |
| `make ci` passes on the pull request (the open gate of [record 0008](0008-documentation-integrity-ci-workflow.md)) | The pull request from `vli-04-static` to `main` shows the check `ci / make ci` passed |
| `make ci` passes on the merge commit | The `ci` run of the push to `main` for the merge commit passed |
| The release page exists | `https://github.com/volod/vl-itree/releases/tag/v2.1.0` shows the notes of [v2.1.0](../../release-notes/v2.1.0.md) |
| The tag resolves to the merge commit | after `git fetch origin --tags`, `git rev-parse 'v2.1.0^{commit}'` prints the SHA of the merge commit on `origin/main` |

If the CI run fails, the fix becomes a new agent task before the merge (scope boundary of the
task); the reviewed tree does not change otherwise.

**First CI run (2026-12-18): failed.** On GitHub the launcher suite failed 2 of 50 checks: the
mount check read every mount as creatable, because that Compose writes `create_host_path: false`
differently from Compose v5. Fixed in the tests by
[record 0012](0012-adhoc-ci-create-host-path.md); the first gate stays open until a run on the
fixed tree passes.

## Handoff

- Plan counts before: Agent Implementation Tasks 0, Human-Assisted Tasks 1 (HUMAN-GATED 1, next
  `release-v2-1-0`). After: Agent Implementation Tasks 0, Human-Assisted Tasks 0.
- `make ci` passes: guard 2, launcher 52, layout 23, repository 11, up 21, verify 28; no files or
  Docker objects left. `git diff --check` clean.
- Registry: `upgrade-path` stays `shipped`.
- Owner actions: review and commit this change on `vli-04-static` and push it; open the pull
  request to `main` and confirm the first CI run; merge; tag `v2.1.0` on the merge commit; publish
  the GitHub release with the notes; give KN the tag and the full commit SHA.
- KN: before its first `make up` with 2.1.0, one owner change of its volume (`sudo chown` or the
  container command of [From 2.0.0 to 2.1.0](../../upgrade.md#from-200-to-210)), then
  `make verify`.
- This record stays open until the gates hold. To close it, set the status to accepted with the
  merge commit and the release; an agent can report `git rev-parse 'v2.1.0^{commit}'` for it.
