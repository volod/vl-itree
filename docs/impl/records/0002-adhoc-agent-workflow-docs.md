# 0002 adhoc agent-workflow-docs

Status: accepted (ships in 2.1.0; release: [record 0011](0011-upgrade-path-release-v2-1-0.md))

## Work contract

Direct request: adopt the agent files, development documentation, documentation model and task
execution flow of `volod/agent-py`, kept simple and lightweight, with its main principles
(including: agents do not commit). Adapt the layout; vl-itree stays a thin envelope around the
InvenTree containers and supports production-grade deployment. Do not commit.

## Implementation and decisions

- Added `AGENTS.md` (canonical rules), `CLAUDE.md` (`@AGENTS.md`) and `GEMINI.md` (routing).
- Added `docs/README.md`, `docs/design/spec.md` (principles, boundaries, capabilities, registry),
  `docs/guide/` (development, planning workflow, testing) and `docs/impl/` (plan, current-state
  index, records, closed-research register).
- Operator documents stay at `docs/*.md`: they are the current-state pages, and KN refers to
  `docs/upgrade.md` and `docs/kn-api-user.md` by path. Only `development.md` and `testing.md`
  moved to `docs/guide/`.
- agent-py's Python checkers are not adopted. A short check in `tests/test-repository.sh` covers
  the registry, plan fields, lanes and the records index; `make plan-status` is an awk script.

## Acceptance evidence

- `make ci` passes (see the final report of the session).

## Handoff

Owner review of the working-tree changes; nothing is committed.

Update (record 0009): the owner reviewed and committed the work on branch `vli-04-static`
(`d020e9f`); it ships with 2.1.0.
