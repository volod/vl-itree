# 0008 documentation-integrity ci-workflow

Status: accepted (ships in 2.1.0; its first run on GitHub is an owner gate of [record 0011](0011-upgrade-path-release-v2-1-0.md))

## Work contract

```markdown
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
```

Taken up as the `Requires` of `pre-release-audit-v2-1-0` (record 0009), so the audit reviews the
tree that becomes 2.1.0.

## Implementation and decisions

- `.github/workflows/ci.yml`: triggers `pull_request` (every branch) and `push` to `main`;
  `permissions: contents: read`; one job `make ci` on `ubuntu-24.04` (a fixed runner image
  instead of `ubuntu-latest`), 15 minute timeout. Steps: checkout, ShellCheck, host tool
  versions, `make ci`. A newer push to a pull request cancels its running check; runs on `main`
  always finish.
- **Checkout pinned by commit.** `actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1`,
  release v7.0.1, the latest release (not a pre-release, published 2026-07-20), read with
  `git ls-remote --tags https://github.com/actions/checkout` and the GitHub releases API; the tag
  is lightweight, so the SHA is the commit. Its `action.yml` at that commit runs on `node24`.
  `persist-credentials: false`, so the token is not kept in the checkout.
- **ShellCheck** comes from the runner image; the step installs it with apt only if it is
  missing, and prints the version.
- **Beyond the outcome:** `tests/test-repository.sh` now checks the workflow itself: it runs
  `make ci`, every `uses:` is pinned by a full 40-hex commit SHA, and no workflow reads
  `secrets.`. The ASCII check covers `.github`. The pinning rule mirrors the image pins.
- The two launcher checks that read a pinned image from the local store (server command, image
  volumes) print `SKIP` on the runner, because CI pulls no image. Documented in
  [Testing](../../guide/testing.md#continuous-integration) with the advice to run `make ci` on a
  host with the images after a pin change.
- Requiring the check before a merge is a branch protection setting; documented as an owner
  choice, not configured here.
- Documentation: Testing (new section "Continuous integration", test list), README layout,
  configuration file table, development guide layout, specification (Documentation integrity),
  `AGENTS.md` (the gate line), release notes 2.1.0.

## Acceptance evidence

- `make ci` passes locally (final counts in record 0009).
- Simulated CI checkout: a fresh clone of the repository in the session scratchpad, with the
  working tree copied in and staged (`git add -A`, nothing committed), so that `.github` is a
  tracked root entry as on GitHub: `make ci` passed (guard 2, launcher 51, layout 23,
  repository 11, up 20, verify 28; no files or Docker objects left).
- Each new rule fails when broken (in that clone): `.github` removed from the allowed root
  entries, `checkout@v7` instead of the SHA, a `${{ secrets.X }}` step, `run: make test` instead
  of `make ci`, a non-ASCII byte in the workflow: each `Result: 10 passed, 1 failed` with its
  own message; restored: 11 passed. The clone was deleted afterwards.
- The workflow parses as YAML (PyYAML): triggers, permissions, concurrency and the four steps
  as intended.
- **Open gate:** the workflow passes on the pull request that adds it (owner confirms the run).
  It cannot run before the owner pushes the commit; moved to the acceptance gates of
  `release-v2-1-0`.

## Handoff

- Plan counts before: Agent Implementation Tasks 2 (CLEAR 1, RUN NEEDED 1), Human-Assisted 1
  (HUMAN-GATED 1). After this record and record 0009: Agent Implementation Tasks 1 (RUN NEEDED 1,
  the optional `no-new-privileges`), Human-Assisted 1 (HUMAN-GATED 1).
- Registry: `documentation-integrity` stays `shipped`; its section now names the CI run.
- Owner actions: review and commit `.github/workflows/ci.yml` with the rest of the working tree;
  open the pull request and confirm the `make ci` run; optionally require the check in the
  branch protection of `main`.
