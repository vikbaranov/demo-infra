# demo-infra: single entry point for Terraform.
# make <plan|apply|destroy|state> LAYER=<NN-name> [ENV=dev] [REGION=us-east-1] [CLUSTER=<name>] [DRY_RUN=1] [TF_ARGS=...]
# The AWS profile is passed only via AWS_PROFILE.

SHARED_LAYERS   := 00-bootstrap 01-shared 05-dns
CLUSTER_LAYERS  := 20-eks 40-platform 45-gitops
REGIONAL_LAYERS := 10-network 30-data 50-edge

REGION ?= us-east-1
RUN := $(if $(DRY_RUN),@echo ,)

ifneq ($(filter plan apply destroy state,$(MAKECMDGOALS)),)

ifeq ($(LAYER),)
$(error LAYER= is required)
endif
ifeq ($(filter $(LAYER),$(SHARED_LAYERS) $(REGIONAL_LAYERS) $(CLUSTER_LAYERS)),)
$(error unknown layer: $(LAYER))
endif
ifneq ($(filter $(LAYER),$(CLUSTER_LAYERS)),)
ifeq ($(CLUSTER),)
$(error CLUSTER= is required for layer $(LAYER))
endif
else ifneq ($(CLUSTER),)
$(error CLUSTER= is only allowed for layers: $(CLUSTER_LAYERS))
endif

LAYER_NAME := $(shell echo '$(LAYER)' | sed 's/^[0-9]*-//')

ifneq ($(filter $(LAYER),$(SHARED_LAYERS)),)
  STATE_PATH   := shared/$(LAYER)
  BACKEND_HCL  := $(CURDIR)/envs/shared/backend.hcl
  VAR_FILES    := $(CURDIR)/envs/shared/shared.tfvars
  OPT_VARFILE  := $(CURDIR)/envs/shared/$(LAYER_NAME).tfvars
else
  ifeq ($(ENV),)
$(error ENV= is required for layer $(LAYER))
  endif
  ifeq ($(ENV),shared)
$(error ENV=shared is not allowed for layer $(LAYER))
  endif
  ifneq ($(filter $(LAYER),$(CLUSTER_LAYERS)),)
    STATE_PATH := $(ENV)/$(REGION)/$(LAYER)/$(CLUSTER)
  else
    STATE_PATH := $(ENV)/$(REGION)/$(LAYER)
  endif
  BACKEND_HCL  := $(CURDIR)/envs/$(ENV)/backend.hcl
  VAR_FILES    := $(CURDIR)/envs/$(ENV)/$(REGION)/env.tfvars
  OPT_VARFILE  := $(CURDIR)/envs/$(ENV)/$(REGION)/$(LAYER_NAME).tfvars
  ifneq ($(filter $(LAYER),$(CLUSTER_LAYERS)),)
    CLUSTER_VARFILE := $(CURDIR)/envs/$(ENV)/$(REGION)/clusters/$(CLUSTER).tfvars
    ifeq ($(wildcard $(CLUSTER_VARFILE)),)
$(error missing file clusters/$(CLUSTER).tfvars ($(CLUSTER_VARFILE)))
    endif
  endif
endif

ifneq ($(wildcard $(OPT_VARFILE)),)
  VAR_FILES += $(OPT_VARFILE)
endif
VAR_FILES += $(CLUSTER_VARFILE)

STACK_DIR    := $(CURDIR)/stacks/$(LAYER)
TF_DATA_DIR  := $(CURDIR)/.terraform-data/$(STATE_PATH)
VAR_ARGS     := $(foreach f,$(VAR_FILES),-var-file=$(f)) -var=layer=$(LAYER)
INIT_ARGS    := -input=false -reconfigure -backend-config=$(BACKEND_HCL) -backend-config=key=$(STATE_PATH).tfstate
TF           := TF_DATA_DIR=$(TF_DATA_DIR) terraform -chdir=$(STACK_DIR)

endif

.PHONY: plan apply destroy state fmt validate lint test

plan:
	$(RUN) $(TF) init $(INIT_ARGS)
	$(RUN) $(TF) plan -input=false $(VAR_ARGS) -out=$(TF_DATA_DIR)/plan.tfplan

apply:
	$(RUN) $(TF) init $(INIT_ARGS)
	$(RUN) $(TF) apply -input=false $(VAR_ARGS) $(TF_ARGS)

destroy:
	$(RUN) $(TF) init $(INIT_ARGS)
	$(RUN) $(TF) destroy -input=false $(VAR_ARGS) $(TF_ARGS)

# make state ... TF_ARGS="list" | TF_ARGS="rm <address>..."
state:
	$(RUN) $(TF) init $(INIT_ARGS)
	$(RUN) $(TF) state $(TF_ARGS)

fmt:
	terraform fmt -recursive

validate:
	terraform fmt -check -recursive
	@set -e; for d in stacks/*/; do s=$$(basename $$d); \
	  echo "validate $$s"; \
	  export TF_DATA_DIR="$(CURDIR)/.terraform-data/validate/$$s"; \
	  terraform -chdir=$$d init -backend=false -input=false >/dev/null; \
	  terraform -chdir=$$d validate; \
	done

lint:
	tflint --init --config=$(CURDIR)/.tflint.hcl
	tflint --recursive --config=$(CURDIR)/.tflint.hcl

test:
	bats tests
	@set -e; for d in stacks/*/; do \
	  [ -d $$d/tests ] || continue; s=$$(basename $$d); \
	  echo "test $$s"; \
	  export TF_DATA_DIR="$(CURDIR)/.terraform-data/validate/$$s"; \
	  terraform -chdir=$$d init -backend=false -input=false >/dev/null; \
	  terraform -chdir=$$d test; \
	done
