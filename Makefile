TF ?= terraform

.DEFAULT_GOAL := help
.PHONY: help init fmt fmt-check validate plan apply destroy clean check

help: ## Show this help
	@grep -hE '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) \
		| awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-12s\033[0m %s\n", $$1, $$2}'

init: ## Download providers and initialize the working directory
	$(TF) init

fmt: ## Rewrite all .tf files to canonical format
	$(TF) fmt -recursive

fmt-check: ## Fail if any .tf file is not canonically formatted
	$(TF) fmt -recursive -check -diff

validate: ## Validate configuration against provider schemas
	$(TF) validate

check: fmt-check validate ## Everything CI runs

plan: ## Show the execution plan (needs terraform.tfvars)
	$(TF) plan

apply: ## Create/update the workspace and lakehouse
	$(TF) apply

destroy: ## Tear everything down — do this after each session, NAT bills hourly
	$(TF) destroy

clean: ## Remove local plan files (state and .terraform are left alone)
	rm -f *.tfplan
