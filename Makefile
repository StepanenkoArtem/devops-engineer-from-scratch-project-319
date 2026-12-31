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

K8S_DIR ?= k8s
K8S_SCHEMA_VERSION ?= 1.37.2
KUBE_CONTEXT ?= do-lon1-bulletins-cluster
KUBECTL := kubectl --context $(KUBE_CONTEXT)
CONFIG_OUTPUTS := database_host database_port app_database_name app_database_user \
	app_spaces_bucket app_spaces_region app_spaces_endpoint
APP_SECRET_OUTPUTS :=app_database_password app_spaces_access_id app_spaces_secret_key
ADMIN_SECRET_OUTPUTS := admin_database_user admin_database_password
JOB_OUTPUTS := database_host database_port app_database_name
K8S_NAMESPACE := bulletins
GRANT_JOB := grant-job
APP_DEPLOYMENT := bulletins-app
APP_SERVICE := bulletins-service
CURL_IMAGE ?= curlimages/curl:8.10.1
METRICS_SERVER_VERSION ?= v0.9.2
METRICS_SERVER_URL := https://github.com/kubernetes-sigs/metrics-server/releases/download/$(METRICS_SERVER_VERSION)/components.yaml
MONITORING_NAMESPACE := monitoring
MONITORING_RELEASE := monitoring
MONITORING_VALUES := monitoring/values.yaml
MONITORING_CHART_VERSION ?= 4.6.4
MONITORING_CHART := k8s-monitoring --repo https://grafana.github.io/helm-charts --version $(MONITORING_CHART_VERSION)
MONITORING_SECRET_OUTPUTS := grafana_cloud_token
render = set -euo pipefail; \
	$(foreach o,$(2),$(o)="$$($(TF) output -raw $(o))"; export $(o);) \
	envsubst < $(K8S_DIR)/$(1)

.PHONY: help
help: ## Show this help
	@awk 'BEGIN {FS = ":.*##"; printf "\nUsage: make \033[36m<target>\033[0m\n"} \
		/^[a-zA-Z0-9_-]+:.*?##/ { printf "  \033[36m%-20s\033[0m %s\n", $$1, $$2 } \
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

##@ Kubernetes

.PHONY: apply-metrics-server
apply-metrics-server: ## Install the pinned metrics-server, which feeds the autoscaler and kubectl top
	$(KUBECTL) apply -f $(METRICS_SERVER_URL)
	$(KUBECTL) -n kube-system rollout status deployment/metrics-server --timeout=120s

.PHONY: apply-k8s
apply-k8s: apply-metrics-server ## Apply the manifests in dependency order, fill templates from terraform output, wait for the rollout
	$(KUBECTL) apply -f $(K8S_DIR)/namespace.yaml
	$(call render,configmap.yaml,$(CONFIG_OUTPUTS)) | $(KUBECTL) apply -f -
	$(call render,secret.yaml,$(APP_SECRET_OUTPUTS)) | $(KUBECTL) apply -f -
	$(call render,db-admin-secret.yaml,$(ADMIN_SECRET_OUTPUTS)) | $(KUBECTL) apply -f -
	$(KUBECTL) -n $(K8S_NAMESPACE) delete job $(GRANT_JOB) --ignore-not-found
	$(call render,grant-job.yaml,$(JOB_OUTPUTS)) | $(KUBECTL) apply -f -
	$(KUBECTL) -n $(K8S_NAMESPACE) wait --for=condition=complete --timeout=180s job/$(GRANT_JOB)
	$(KUBECTL) apply -f $(K8S_DIR)/pdb.yaml
	$(KUBECTL) apply -f $(K8S_DIR)/deployment.yaml
	$(KUBECTL) apply -f $(K8S_DIR)/hpa.yaml
	$(KUBECTL) apply -f $(K8S_DIR)/service.yaml
	$(KUBECTL) -n $(K8S_NAMESPACE) rollout status deployment/$(APP_DEPLOYMENT) --timeout=600s

.PHONY: diff-k8s
diff-k8s: ## Show what apply-k8s would change, with Secret values masked
	$(KUBECTL) diff -f $(K8S_DIR)/namespace.yaml || [ $$? -eq 1 ]
	$(call render,configmap.yaml,$(CONFIG_OUTPUTS)) | $(KUBECTL) diff -f - || [ $$? -eq 1 ]
	$(call render,secret.yaml,$(APP_SECRET_OUTPUTS)) | $(KUBECTL) diff -f - || [ $$? -eq 1 ]
	$(call render,db-admin-secret.yaml,$(ADMIN_SECRET_OUTPUTS)) | $(KUBECTL) diff -f - || [ $$? -eq 1 ]
	$(call render,grant-job.yaml,$(JOB_OUTPUTS)) | $(KUBECTL) diff -f - || [ $$? -eq 1 ]
	$(KUBECTL) diff -f $(K8S_DIR)/pdb.yaml -f $(K8S_DIR)/deployment.yaml -f $(K8S_DIR)/hpa.yaml -f $(K8S_DIR)/service.yaml || [ $$? -eq 1 ]

.PHONY: status-k8s
status-k8s: ## Show the app's Deployment, autoscaler, disruption budget, pods, grant Job and Service endpoints
	$(KUBECTL) -n $(K8S_NAMESPACE) get deployments,horizontalpodautoscalers,poddisruptionbudgets,pods,jobs,services,endpointslices -o wide

.PHONY: smoke-k8s
smoke-k8s: ## Call the app through its Service from a throwaway pod inside the cluster
	$(KUBECTL) -n $(K8S_NAMESPACE) run smoke --rm -i --restart=Never --image=$(CURL_IMAGE) -- \
		curl -fsS -o /dev/null -w '%{http_code}\n' http://$(APP_SERVICE)/api/bulletins

.PHONY: port-forward-k8s
port-forward-k8s: ## Forward localhost:8080 to the app's Service; stop with Ctrl+C
	$(KUBECTL) -n $(K8S_NAMESPACE) port-forward service/$(APP_SERVICE) 8080:80

##@ Monitoring

.PHONY: template-monitoring
template-monitoring: ## Print the manifests the monitoring chart renders, without touching the cluster
	helm template $(MONITORING_RELEASE) $(MONITORING_CHART) -n $(MONITORING_NAMESPACE) -f $(MONITORING_VALUES)

.PHONY: apply-monitoring
apply-monitoring: ## Install or upgrade the agents that send metrics and pod logs to Grafana Cloud
	$(KUBECTL) apply -f $(K8S_DIR)/monitoring-namespace.yaml
	$(call render,monitoring-secret.yaml,$(MONITORING_SECRET_OUTPUTS)) | $(KUBECTL) apply -f -
	helm --kube-context $(KUBE_CONTEXT) upgrade --install $(MONITORING_RELEASE) $(MONITORING_CHART) \
		-n $(MONITORING_NAMESPACE) -f $(MONITORING_VALUES) --wait --timeout 5m
	$(KUBECTL) -n $(MONITORING_NAMESPACE) wait --for=create daemonset/$(MONITORING_RELEASE)-alloy-logs \
		deployment/$(MONITORING_RELEASE)-alloy-metrics --timeout=120s
	$(KUBECTL) -n $(MONITORING_NAMESPACE) rollout status daemonset/$(MONITORING_RELEASE)-alloy-logs --timeout=180s
	$(KUBECTL) -n $(MONITORING_NAMESPACE) rollout status deployment/$(MONITORING_RELEASE)-alloy-metrics --timeout=180s

.PHONY: status-monitoring
status-monitoring: ## Show the Helm release and the pods of the monitoring agents
	helm --kube-context $(KUBE_CONTEXT) -n $(MONITORING_NAMESPACE) list
	$(KUBECTL) -n $(MONITORING_NAMESPACE) get daemonsets,deployments,pods -o wide

##@ Inspection

.PHONY: list-terraform
list-terraform: ## List the resources in the state
	$(TF) state list

.PHONY: output-terraform
output-terraform: ## Show the outputs with sensitive values masked
	$(TF) output

##@ Quality

.PHONY: lint
lint: lint-terraform lint-k8s ## Run every check that needs no cluster

.PHONY: lint-k8s
lint-k8s: ## Check the manifests against the Kubernetes API schemas
	kubeconform -strict -summary -kubernetes-version $(K8S_SCHEMA_VERSION) $(K8S_DIR)

.PHONY: lint-terraform
lint-terraform: ## Check formatting, validate the configuration and run tflint
	terraform fmt -check -recursive $(TF_DIR)
	$(TF) validate
	tflint --config $(CURDIR)/.tflint.hcl --chdir=$(TF_DIR)
