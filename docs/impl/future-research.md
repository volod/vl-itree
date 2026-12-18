# Closed Research Register

Research questions that were investigated to a decision and stopped, with what would reopen each.
Check it before opening a research task. It is not a backlog: open work lives in the
[plan](plan.md), behavior in [current state](current.md), evidence in [records](records/README.md).

Each section is one closed question:

```markdown
## `task-id` -- the question in a few words

### Question

### Answer

(The decision and a link to the record with the evidence.)

### Reopening condition

(A measurement or a change in the world, never "more effort".)

### Do not re-run

- A dead direction -- what closed it.
```

## `core-static-on-start` -- can the image collect static files by itself?

### Question

Can a setting of the pinned InvenTree image make the server collect its core static files when
the container starts, so `up` needs no extra step?

### Answer

No, for 1.7.6. `init.sh` only creates directories; `INVENTREE_AUTO_UPDATE` only runs migrations;
the server copies only plugin static files when it loads plugins. `up` therefore runs
`invoke static --clear` after the stack is healthy.
Evidence: [record 0001](records/0001-adhoc-collect-static-files.md).

### Reopening condition

A pinned InvenTree release documents a setting or entry-point step that collects core static
files at start.

### Do not re-run

- `INVENTREE_AUTO_UPDATE=True` -- read in the 1.7.6 source: migrations only.
- `invoke update` in `up` -- also migrates and backs up, which the stack already handles.
