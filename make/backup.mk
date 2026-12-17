# Backups (docs/backup-restore.md). Each target is one scripts/itree-backup.sh run.
##@ Backup

.PHONY: backup backup-offline backup-before-upgrade

backup: ## Back up database, keys and assets; pauses server and worker
	@$(BACKUP)

backup-offline: ## Back up with every service except the database stopped
	@$(BACKUP) --offline

backup-before-upgrade: ## Offline backup that leaves the stack stopped (before an upgrade)
	@$(BACKUP) --offline --no-restart
