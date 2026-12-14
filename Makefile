# demo-infra: single entry point for Terraform.
# make <plan|apply|destroy|state> STACK=<scope>/<level>-<name> [ENV=dev] [REGION=us-east-1] [CLUSTER=<name>] [DRY_RUN=1] [TF_ARGS=...]
# The scope is account, env or cluster. The AWS profile is passed only via AWS_PROFILE.

REGION ?= us-east-1
RUN := $(if $(DRY_RUN),@echo ,)

ifneq ($(filter plan apply destroy state,$(MAKECMDGOALS)),)

ifeq ($(STACK),)
$(error STACK= is required)
endif
ifeq ($(shell echo '$(STACK)' | grep -E '^(account|env|cluster)/[0-9]-[a-z]+$$'),)
$(error STACK must be <scope>/<level>-<name>, for example env/1-network)
endif
ifeq ($(wildcard $(CURDIR)/stacks/$(STACK)/.),)
$(error unknown stack: $(STACK))
endif

SCOPE := $(firstword $(subst /, ,$(STACK)))
NAME  := $(shell echo '$(STACK)' | sed 's|^[^/]*/[0-9]-||')

ifeq ($(SCOPE),cluster)
ifeq ($(CLUSTER),)
$(error CLUSTER= is required for stack $(STACK))
endif
else ifneq ($(CLUSTER),)
$(error CLUSTER= is only allowed for cluster stacks)
endif

ifeq ($(SCOPE),account)
  # Account stacks have no environment: ENV from the shell is ignored.
  override ENV :=
  STATE_PATH   := shared/$(NAME)
  BACKEND_HCL  := $(CURDIR)/envs/shared/backend.hcl
  VAR_FILES    := $(CURDIR)/envs/shared/shared.tfvars
  OPT_VARFILE  := $(CURDIR)/envs/shared/$(NAME).tfvars
else
  ifeq ($(ENV),)
$(error ENV= is required for stack $(STACK))
  endif
  ifeq ($(ENV),shared)
$(error ENV=shared is not allowed for stack $(STACK))
  endif
  ifeq ($(SCOPE),cluster)
    STATE_PATH := $(ENV)/$(REGION)/$(NAME)/$(CLUSTER)
  else
    STATE_PATH := $(ENV)/$(REGION)/$(NAME)
  endif
  BACKEND_HCL  := $(CURDIR)/envs/$(ENV)/backend.hcl
  VAR_FILES    := $(CURDIR)/envs/$(ENV)/$(REGION)/env.tfvars
  OPT_VARFILE  := $(CURDIR)/envs/$(ENV)/$(REGION)/$(NAME).tfvars
  ifeq ($(SCOPE),cluster)
    CLUSTER_VARFILE := $(CURDIR)/envs/$(ENV)/$(REGION)/clusters/$(CLUSTER).tfvars
    ifeq ($(wildcard $(CLUSTER_VARFILE)),)
$(error missing file clusters/$(CLUSTER).tfvars ($(CLUSTER_VARFILE)))
    endif
  endif
endif

# account/1-shared has the same file name as the common shared.tfvars: pass it once.
ifneq ($(wildcard $(OPT_VARFILE)),)
  ifeq ($(filter $(OPT_VARFILE),$(VAR_FILES)),)
    VAR_FILES += $(OPT_VARFILE)
  endif
endif
VAR_FILES += $(CLUSTER_VARFILE)

STACK_DIR    := $(CURDIR)/stacks/$(STACK)
TF_DATA_DIR  := $(CURDIR)/.terraform-data/$(STATE_PATH)
VAR_ARGS     := $(foreach f,$(VAR_FILES),-var-file=$(f)) -var=stack=$(STACK)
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
	scripts/check-stack-reads.sh
	terraform fmt -check -recursive
	@set -e; for d in stacks/*/*/; do s=$${d#stacks/}; s=$${s%/}; \
	  echo "validate $$s"; \
	  export TF_DATA_DIR="$(CURDIR)/.terraform-data/validate/$$s"; \
	  terraform -chdir=$$d init -backend=false -input=false >/dev/null; \
	  terraform -chdir=$$d validate; \
	done

lint:
	tflint --init --config=$(CURDIR)/.tflint.hcl
	@set -e; for d in stacks/*/*/; do \
	  echo "lint $${d#stacks/}"; \
	  tflint --chdir=$$d --config=$(CURDIR)/.tflint.hcl; \
	done

test:
	bats tests
	@set -e; for d in stacks/*/*/; do \
	  [ -d $$d/tests ] || continue; s=$${d#stacks/}; s=$${s%/}; \
	  echo "test $$s"; \
	  export TF_DATA_DIR="$(CURDIR)/.terraform-data/validate/$$s"; \
	  terraform -chdir=$$d init -backend=false -input=false >/dev/null; \
	  terraform -chdir=$$d test; \
	done
