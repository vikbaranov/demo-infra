# Makefile

The `Makefile` is the only entry point for Terraform in this repository.

```sh
make <plan|apply|destroy|state> STACK=<scope>/<level>-<name> [ENV=<env>] [REGION=<region>] [CLUSTER=<cluster>] [DRY_RUN=1] [TF_ARGS=<args>]
make <fmt|validate|lint|test>
```

## Targets

| Target | Commands |
|---|---|
| `plan` | `terraform init`, then `terraform plan -input=false <var args> -out=.terraform-data/<state path>/plan.tfplan` |
| `apply` | `terraform init`, then `terraform apply -input=false <var args> $(TF_ARGS)` |
| `destroy` | `terraform init`, then `terraform destroy -input=false <var args> $(TF_ARGS)` |
| `state` | `terraform init`, then `terraform state $(TF_ARGS)` |
| `fmt` | `terraform fmt -recursive` |
| `validate` | `scripts/check-stack-reads.sh`, then `terraform fmt -check -recursive`, then `init -backend=false` and `validate` in each `stacks/*/*/` |
| `lint` | `tflint --init`, then `tflint --chdir=<stack>` with `.tflint.hcl` in each `stacks/*/*/` |
| `test` | `bats tests`, then `terraform test` in each stack with a `tests/` directory |

- `init` uses `-input=false -reconfigure -backend-config=<backend.hcl> -backend-config=key=<state path>.tfstate`.
- `apply` and `destroy` do not use the plan file of `plan`. They make a new plan and ask for approval.

## Variables

| Variable | Default | Required | Purpose |
|---|---|---|---|
| `STACK` | — | For `plan`, `apply`, `destroy`, `state` | Stack path under `stacks/`, in the form `<scope>/<level>-<name>`, for example `env/1-network`. The scope is the first part. The `Makefile` has no list of stacks. |
| `ENV` | — | For `env` and `cluster` stacks | Environment directory in `envs/`. `ENV=shared` is not allowed. Not allowed for `account` stacks. |
| `REGION` | `us-east-1` | No | Region directory in `envs/<env>/` and part of the state key. Not used by `account` stacks. |
| `CLUSTER` | — | For `cluster` stacks only | Cluster name. Selects `clusters/<cluster>.tfvars` and the state key. Not allowed for other stacks. |
| `DRY_RUN` | — | No | If set, `make` prints the Terraform commands and does not run them. |
| `TF_ARGS` | — | No | Extra arguments for `apply` and `destroy`, for example `-auto-approve` or `-target=<address>`. For `state`, the subcommand and its arguments, for example `list`. |

AWS credentials come only from the environment, for example `AWS_PROFILE=<profile>`.

`REGION` does not set the AWS region. The `region` value in `env.tfvars` sets it. Keep them equal.

## Scopes

| Scope | Stacks | Needs |
|---|---|---|
| `account` | `account/0-bootstrap`, `account/1-shared` | No `ENV`, no `CLUSTER` |
| `env` | `env/1-network`, `env/2-data`, `env/2-edge` | `ENV` |
| `cluster` | `cluster/2-eks`, `cluster/3-platform`, `cluster/4-gitops` | `ENV` and `CLUSTER` |

For the apply order, see [Stacks and the SSM contract](../stacks.md#apply-order).

## State keys

`<name>` is the stack directory name without the level, for example `network` for `env/1-network`.

| Scope | State key | Backend file |
|---|---|---|
| `account` | `shared/<name>.tfstate` | `envs/shared/backend.hcl` |
| `env` | `<env>/<region>/<name>.tfstate` | `envs/<env>/backend.hcl` |
| `cluster` | `<env>/<region>/<name>/<cluster>.tfstate` | `envs/<env>/backend.hcl` |

The Terraform data directory is `.terraform-data/<state path>`. `<state path>` is the state key without `.tfstate`.

## Var files

The `Makefile` adds the files in this order.

| Scope | Var files |
|---|---|
| `account` | `envs/shared/shared.tfvars`, then `envs/shared/<name>.tfvars` if it exists |
| `env` | `envs/<env>/<region>/env.tfvars`, then `envs/<env>/<region>/<name>.tfvars` if it exists |
| `cluster` | `envs/<env>/<region>/env.tfvars`, then `envs/<env>/<region>/<name>.tfvars` if it exists, then `envs/<env>/<region>/clusters/<cluster>.tfvars` |

The `Makefile` passes a file one time. For `account/1-shared`, `<name>.tfvars` is `shared.tfvars`, so the `Makefile` does not add it again.

The `Makefile` also adds `-var=stack=<scope>/<level>-<name>` to all stacks.

| Stack | Var files today |
|---|---|
| `account/0-bootstrap` | `envs/shared/shared.tfvars`, `envs/shared/bootstrap.tfvars` |
| `account/1-shared` | `envs/shared/shared.tfvars` |
| `env/1-network` | `env.tfvars`, `network.tfvars` |
| `env/2-data` | `env.tfvars`, `data.tfvars` |
| `env/2-edge` | `env.tfvars`, `edge.tfvars` |
| `cluster/2-eks` | `env.tfvars`, `clusters/<cluster>.tfvars` |
| `cluster/3-platform` | `env.tfvars`, `clusters/<cluster>.tfvars` |
| `cluster/4-gitops` | `env.tfvars`, `gitops.tfvars`, `clusters/<cluster>.tfvars` |

## Errors

| Message | Cause |
|---|---|
| `STACK= is required` | `STACK` is not set. |
| `STACK must be <scope>/<level>-<name>, for example env/1-network` | `STACK` has no scope, or it does not match `^(account\|env\|cluster)/[0-9]-[a-z]+$`. |
| `unknown stack: <stack>` | The directory `stacks/<stack>` does not exist. |
| `CLUSTER= is required for stack <stack>` | A `cluster` stack has no `CLUSTER`. |
| `CLUSTER= is only allowed for cluster stacks` | `CLUSTER` is set for an `account` or `env` stack. |
| `ENV= is required for stack <stack>` | An `env` or `cluster` stack has no `ENV`. |
| `ENV= is not allowed for stack <stack>` | `ENV` is set for an `account` stack. |
| `ENV=shared is not allowed for stack <stack>` | `ENV=shared` is set for an `env` or `cluster` stack. |
| `missing file clusters/<cluster>.tfvars (...)` | The cluster file does not exist. |

## Examples

```sh
make plan STACK=account/0-bootstrap
make apply STACK=env/1-network ENV=dev
make apply STACK=cluster/2-eks ENV=dev CLUSTER=dev-shared
make apply STACK=cluster/4-gitops ENV=dev CLUSTER=dev-shared TF_ARGS=-auto-approve
make plan STACK=env/2-edge ENV=dev DRY_RUN=1
make state STACK=cluster/4-gitops ENV=dev CLUSTER=dev-shared TF_ARGS=list
```
