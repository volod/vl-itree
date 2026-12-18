# Documentation

Back to the [README](../README.md).

## Document ownership

| Question | Source of truth |
| --- | --- |
| What does vl-itree promise, and how is it evaluated? | [Specification](design/spec.md) |
| What work remains? | [Plan](impl/plan.md) |
| What exists now, and how do I operate it? | [Current implementation](impl/current.md) and the operator pages below |
| What evidence closed a task? | [Task records](impl/records/README.md) |
| Was this already investigated? | [Closed-research register](impl/future-research.md) |
| How is work done? | [AGENTS.md](../AGENTS.md), [development](guide/development.md), [planning workflow](guide/planning-workflow.md), [testing](guide/testing.md) |
| What changed in a release? | [Release notes](release-notes/) |

## Operator pages

| Page | Contents |
| --- | --- |
| [configuration.md](configuration.md) | Files, settings and defaults, runtime env, data ownership, instances, commands, script constants, troubleshooting |
| [secrets.md](secrets.md) | Where secrets live, password policy, database password rotation |
| [network-tls.md](network-tls.md) | Ports, remote access over HTTPS, certificate modes, client trust |
| [backup-restore.md](backup-restore.md) | Backup contents and the restore procedure |
| [upgrade.md](upgrade.md) | From 2.0.0 to 2.1.0, from 1.x to 2.0, upgrade procedure, PostgreSQL major policy |
| [pinned-images.md](pinned-images.md) | Image tags and digests |
| [kn-api-user.md](kn-api-user.md) | Admin access, read-only `kn-exchange` user and API token |
