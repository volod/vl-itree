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

## `rootless-docker-ownership` -- can the data belong to the user under rootless Docker or userns-remap?

### Question

With rootless Docker or `userns-remap`, container ids map to subordinate host ids. Can the
launcher pick `ITREE_UID:ITREE_GID` so that everything under the data volume still belongs to the
user who runs `make`?

### Answer

No, for either. Rootless Docker maps only container root to the user, and PostgreSQL refuses to
run as root (the image's entry point drops to its own user, a subordinate id on the host).
`userns-remap` maps every container id, root included, to a subordinate id. vl-itree therefore
refuses both before anything is created or started.
Evidence: [record 0006](records/0006-stack-lifecycle-rootless-docker-ownership.md).

### Reopening condition

Docker gains a per-container mapping that keeps the user's id (like Podman's `--userns=keep-id`),
or the specification accepts a database directory that belongs to a subordinate id.

### Do not re-run

- `ITREE_UID=0` under rootless Docker -- PostgreSQL: "root" execution of the PostgreSQL server is
  not permitted.
- `userns_mode: host` for every service -- works, but undoes the isolation the owner configured
  `userns-remap` for; refused by design.
- Running a rootless daemon on the build host -- needs `newuidmap` (package `uidmap`); measured
  instead in throwaway `docker:29-dind-rootless` and `docker:29-dind --userns-remap=default`
  containers.
