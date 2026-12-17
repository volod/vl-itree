# Offline checks. They never start, stop or pull a container (docs/testing.md).
##@ Checks

.PHONY: test shell-lint ci

SHELL_FILES = $(shell find "$(PROJECT_ROOT)/scripts" "$(PROJECT_ROOT)/tests" -type f -name '*.sh' | sort)

TEST_FILES = $(sort $(wildcard $(PROJECT_ROOT)/tests/test-*.sh))

test: ## Run the offline tests (launcher, layout, repository rules)
	@failed=0; for t in $(TEST_FILES); do \
		echo "### $$(basename "$$t")"; bash "$$t" || failed=1; echo; \
	done; exit $$failed

shell-lint: ## Check every shell script with bash -n and ShellCheck
	@for f in $(SHELL_FILES); do bash -n "$$f" || exit 1; done
	@command -v shellcheck >/dev/null 2>&1 || { echo "ERROR: shellcheck is required"; exit 1; }
	@cd "$(PROJECT_ROOT)" && shellcheck -x -P SCRIPTDIR -S style $(SHELL_FILES)

ci: shell-lint test ## Run every check (the release gate)
