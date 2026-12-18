# Planning (docs/guide/planning-workflow.md). Reads the plan only; changes nothing.
##@ Planning

.PHONY: plan-status

plan-status: ## Count plan tasks per lane and status; show the next task of each lane
	@awk -f "$(PROJECT_ROOT)/make/plan-status.awk" "$(PROJECT_ROOT)/docs/impl/plan.md"
