SHELL := bash
.ONESHELL:
.SHELLFLAGS := -eu -o pipefail -c
.DELETE_ON_ERROR:
MAKEFLAGS += --warn-undefined-variables
MAKEFLAGS += --no-builtin-rules
.DEFAULT_GOAL := help

TF_DIR ?= terraform
TF_PLAN ?= tfplan
TF := terraform -chdir=$(TF_DIR)

.PHONY: help
help: ## Show this help
	@awk 'BEGIN {FS = ":.*##"; printf "\nUsage: make \033[36m<target>\033[0m\n"} \
		/^[a-zA-Z_-]+:.*?##/ { printf "  \033[36m%-20s\033[0m %s\n", $$1, $$2 } \
		/^##@/ { printf "\n\033[1m%s\033[0m\n", substr($$0, 5) }' $(MAKEFILE_LIST)

##@ Infrastructure

.PHONY: terraform
terraform: init-terraform plan-terraform apply-terraform ## Init, plan and apply in one go, with no review of the plan

.PHONY: init-terraform
init-terraform: ## Install the providers and connect to the remote state
	$(TF) init

.PHONY: plan-terraform
plan-terraform: ## Save a plan of the pending changes to terraform/tfplan
	$(TF) plan -out=$(TF_PLAN)

.PHONY: apply-terraform
apply-terraform: ## Apply the plan saved by plan-terraform
	$(TF) apply $(TF_PLAN)

.PHONY: destroy-terraform
destroy-terraform: ## Destroy the infrastructure after a typed confirmation; a non-empty bucket stops it
	$(TF) destroy

##@ Inspection

.PHONY: list-terraform
list-terraform: ## List the resources in the state
	$(TF) state list

.PHONY: output-terraform
output-terraform: ## Show the outputs with sensitive values masked
	$(TF) output

##@ Quality

.PHONY: lint-terraform
lint-terraform: ## Check formatting, validate the configuration and run tflint
	terraform fmt -check -recursive $(TF_DIR)
	$(TF) validate
	tflint --config $(CURDIR)/.tflint.hcl --chdir=$(TF_DIR)
