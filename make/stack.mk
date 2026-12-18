# Stack lifecycle. Each target is one scripts/itree.sh command.
##@ Stack

.PHONY: init check check-dev up up-dev down status logs db-up version export-ca verify verify-dev rotate-db-password \
	prune-images

init: ## Create .env from .env.example with a random database password
	@$(ITREE) init

check: ## Validate the configuration and the compose files; starts nothing
	@$(ITREE) check

check-dev: ## Like check, in development mode (no password checks, loopback only)
	@$(ITREE) check --dev

up: ## Validate, then start or update the stack
	@$(ITREE) up

up-dev: ## Start in development mode (no password checks, loopback only)
	@$(ITREE) up --dev

down: ## Stop and remove the containers; keeps .env and the data
	@$(ITREE) down

status: ## Show the containers of this instance
	@$(ITREE) ps

logs: ## Follow the logs (SERVICE=inventree-server for one service)
	@$(ITREE) logs $(SERVICE)

db-up: ## Start only the database container (restore, maintenance)
	@$(ITREE) db-up

version: ## Show the pinned images and the deployed InvenTree version
	@$(ITREE) version

export-ca: ## Export the internal CA root certificate (CA_FILE=path to choose the file)
	@$(ITREE) export-ca $(CA_FILE)

verify: ## Check that the running instance serves its API and web UI over the site URL (CA_FILE=path to trust)
	@$(ITREE) verify $(CA_FILE)

verify-dev: ## Like verify, for a stack started with up-dev
	@$(ITREE) verify --dev

rotate-db-password: ## Set a new random database password in PostgreSQL and .env
	@$(ITREE) rotate-db-password

prune-images: ## Remove InvenTree images and cached tarballs of earlier pins
	@$(ITREE) prune-images
