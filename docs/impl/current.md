# Current Implementation

What exists now. Intent: [specification](../design/spec.md); remaining work:
[plan](plan.md); closed questions: [closed-research register](future-research.md).

## Areas

The operator documents are the current-state pages. Each describes available behavior, how to
use it and how to verify it. Update the narrowest page in the same change as the behavior.

| Area | Page | Capability |
| --- | --- | --- |
| Images and pins | [pinned-images.md](../pinned-images.md) | `pinned-runtime` |
| Settings, runtime env, instances, commands, constants | [configuration.md](../configuration.md) | `validated-configuration`, `stack-lifecycle` |
| Listeners, remote access, certificates | [network-tls.md](../network-tls.md) | `network-tls` |
| Secrets and password rotation | [secrets.md](../secrets.md) | `secrets` |
| Backups and restore | [backup-restore.md](../backup-restore.md) | `backup-restore` |
| Upgrades and release-note actions | [upgrade.md](../upgrade.md) | `upgrade-path` |
| KN read-only API user | [kn-api-user.md](../kn-api-user.md) | `kn-integration` |
| Offline tests and integration rules | [guide/testing.md](../guide/testing.md) | `documentation-integrity` |
| Development mode | [guide/development.md](../guide/development.md#development-mode) | `stack-lifecycle` |

Task records with acceptance evidence: [records](records/README.md). Release history:
[release notes](../release-notes/).
