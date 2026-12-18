# Offline checks. They never start, stop or pull a container (docs/guide/testing.md).
##@ Checks

.PHONY: test shell-lint ci

SHELL_FILES = $(shell find "$(PROJECT_ROOT)/scripts" "$(PROJECT_ROOT)/tests" -type f -name '*.sh' | sort)

test: ## Run the offline tests under the garbage guard (no temporary files or Docker objects left)
	@bash "$(PROJECT_ROOT)/tests/run.sh"

shell-lint: ## Check every shell script with bash -n and ShellCheck
	@for f in $(SHELL_FILES); do bash -n "$$f" || exit 1; done
	@command -v shellcheck >/dev/null 2>&1 || { echo "ERROR: shellcheck is required"; exit 1; }
	@cd "$(PROJECT_ROOT)" && shellcheck -x -P SCRIPTDIR -S style $(SHELL_FILES)

ci: shell-lint test ## Run every check (the release gate)
