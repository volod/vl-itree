# Planning Workflow

How work moves from the specification through the plan to current-state documentation.

Back to the [documentation index](../README.md).

## Choose the work contract

- **Named plan task:** read the owning [specification](../design/spec.md) section and current-state
  page, check `Requires` and `Dependencies`, and open a [task record](#task-records) before editing.
- **Fix or maintenance request:** the request and the specification are the contract. Open a record
  when the work needs a durable handoff (release, owner action, findings).
- **New capability or changed promise:** extend the specification first
  ([Extending this specification](../design/spec.md#extending-this-specification)), then plan it.
- **Research:** check the [closed-research register](../impl/future-research.md) first. A closed
  question reopens only when its reopening condition holds.

Review findings against the contract: fix what is in scope, attach the rest to an open task or a
new one with observed behavior, impact and an acceptance check.

## Task lanes

**Agent Implementation Tasks**, where an agent can reach acceptance alone:

- `CLEAR`: scripts, tests and docs finish locally with `make ci`.
- `RUN NEEDED`: acceptance includes a declared run on a throwaway instance.

**Human-Assisted Tasks**, where acceptance needs the owner:

- `BLOCKED BY HUMAN`: an agent can prepare, but an owner-provided input gates completion.
- `HUMAN-GATED`: the outcome is an owner decision or action (merge, tag, release, access).

Add `Research: yes` when a well-supported negative result is acceptable.

## Task shape

Task ids are stable lowercase slugs. A heading may end with `(optional)`.

```markdown
### Capability name -- `capability-id`

#### stable-task-id

The unresolved operator problem, in present or future tense.

- Serves: `capability-id` -- [Spec section](../design/spec.md#section)
- Agent status: CLEAR
- Requires: `other-task-id`
- Dependencies: none.
- Outcome: What becomes possible or trustworthy.
- Scope boundary: What is in and explicitly out of scope.
- Execution path: Files, commands and any declared run.
- Acceptance gates: Deterministic checks and the negative-result rule.
- Documentation target: The current-state page to update.
```

`Requires` is optional and names open tasks that must finish first. Every other field is
required. `tests/test-repository.sh` checks the fields, that `Serves` names a registered
capability, and that the status fits the lane. Groups follow registry order; required work comes
before optional work. `make plan-status` counts tasks per lane and shows the first task that is not
waiting on `Requires`.

## Task records

Records keep the work contract and acceptance evidence after a task leaves the plan. Name each
`docs/impl/records/NNNN-<group>-<task-id>.md` with the next unused four-digit number from the
[records index](../impl/records/README.md). For planned work `<group>` is the capability id; for
direct requests it is `adhoc` with a descriptive slug. Copy the
[template](../impl/records/template.md), add the record to the index and advance the next number
in the same change. Numbers are never reused.

## Completion

1. Note the `make plan-status` counts before editing the plan.
2. Run the acceptance gates; record exact commands and results, and any gate still open.
3. Update the current-state page (and the release notes for operator-visible changes).
4. Remove the accepted task, drop its id from other `Requires` fields, and update the registry.
5. A research task that closes negative adds its section to the
   [closed-research register](../impl/future-research.md) in the same change.
6. Run `make ci`, note the counts after, and close the record.
7. Report verification, count changes, affected capabilities and owner actions still open.

Agents do not commit, push, tag or release; those steps are owner actions listed in the record.
