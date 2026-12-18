# vl-itree operator and developer entry points. Targets live in make/*.mk, grouped by their `##@`
# sections; `make help` lists them in include order. Every stack target runs scripts/itree.sh, which
# reads its settings from .env and docker/defaults.env; nothing here repeats a default.
SHELL := /bin/bash
PROJECT_ROOT := $(patsubst %/,%,$(dir $(abspath $(lastword $(MAKEFILE_LIST)))))

.DEFAULT_GOAL := help

include $(PROJECT_ROOT)/make/config.mk
include $(PROJECT_ROOT)/make/stack.mk
include $(PROJECT_ROOT)/make/backup.mk
include $(PROJECT_ROOT)/make/checks.mk
include $(PROJECT_ROOT)/make/plan.mk

##@ General
.PHONY: help
help: ## List available targets
	@awk -f "$(PROJECT_ROOT)/make/help.awk" $(MAKEFILE_LIST)
