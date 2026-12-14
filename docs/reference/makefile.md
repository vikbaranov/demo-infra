# Makefile

The `Makefile` is the only entry point for Terraform in this repository.

```sh
make <plan|apply|destroy|state> LAYER=<layer> [ENV=<env>] [REGION=<region>] [CLUSTER=<cluster>] [DRY_RUN=1] [TF_ARGS=<args>]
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
| `validate` | `terraform fmt -check -recursive`, then `init -backend=false` and `validate` in each `stacks/*/` |
| `lint` | `tflint --init`, then `tflint --recursive` with `.tflint.hcl` |
| `test` | `bats tests`, then `terraform test` in each layer with a `tests/` directory |

- `init` uses `-input=false -reconfigure -backend-config=<backend.hcl> -backend-config=key=<state path>.tfstate`.
- `apply` and `destroy` do not use the plan file of `plan`. They make a new plan and ask for approval.

## Variables

| Variable | Default | Required | Purpose |
|---|---|---|---|
| `LAYER` | — | For `plan`, `apply`, `destroy`, `state` | Layer directory in `stacks/`, for example `10-network`. |
| `ENV` | — | For environment and cluster layers | Environment directory in `envs/`. `ENV=shared` is not allowed. Not used by shared layers. |
| `REGION` | `us-east-1` | No | Region directory in `envs/<env>/` and part of the state key. Not used by shared layers. |
| `CLUSTER` | — | For cluster layers only | Cluster name. Selects `clusters/<cluster>.tfvars` and the state key. Not allowed for other layers. |
| `DRY_RUN` | — | No | If set, `make` prints the Terraform commands and does not run them. |
| `TF_ARGS` | — | No | Extra arguments for `apply` and `destroy`, for example `-auto-approve` or `-target=<address>`. For `state`, the subcommand and its arguments, for example `list`. |

AWS credentials come only from the environment, for example `AWS_PROFILE=<profile>`.

`REGION` does not set the AWS region. The `region` value in `env.tfvars` sets it. Keep them equal.

## Layer types

| Type | Layers |
|---|---|
| Shared (`SHARED_LAYERS`) | `00-bootstrap`, `01-shared`, `05-dns` |
| Environment (`REGIONAL_LAYERS`) | `10-network`, `30-data`, `50-edge` |
| Cluster (`CLUSTER_LAYERS`) | `20-eks`, `40-platform`, `45-gitops` |

## State keys

| Type | State key | Backend file |
|---|---|---|
| Shared | `shared/<layer>.tfstate` | `envs/shared/backend.hcl` |
| Environment | `<env>/<region>/<layer>.tfstate` | `envs/<env>/backend.hcl` |
| Cluster | `<env>/<region>/<layer>/<cluster>.tfstate` | `envs/<env>/backend.hcl` |

The Terraform data directory is `.terraform-data/<state path>`. `<state path>` is the state key without `.tfstate`.

## Var files

`<name>` is the layer directory name without the number, for example `network` for `10-network`. The `Makefile` adds the files in this order.

| Type | Var files |
|---|---|
| Shared | `envs/shared/shared.tfvars`, then `envs/shared/<name>.tfvars` if it exists |
| Environment | `envs/<env>/<region>/env.tfvars`, then `envs/<env>/<region>/<name>.tfvars` if it exists |
| Cluster | `envs/<env>/<region>/env.tfvars`, then `envs/<env>/<region>/<name>.tfvars` if it exists, then `envs/<env>/<region>/clusters/<cluster>.tfvars` |

The `Makefile` also adds `-var=layer=<layer>` to all layers.

| Layer | Var files today |
|---|---|
| `00-bootstrap` | `envs/shared/shared.tfvars`, `envs/shared/bootstrap.tfvars` |
| `01-shared` | `envs/shared/shared.tfvars` |
| `05-dns` | `envs/shared/shared.tfvars`, `envs/shared/dns.tfvars` |
| `10-network` | `env.tfvars`, `network.tfvars` |
| `20-eks` | `env.tfvars`, `clusters/<cluster>.tfvars` |
| `30-data` | `env.tfvars`, `data.tfvars` |
| `40-platform` | `env.tfvars`, `clusters/<cluster>.tfvars` |
| `45-gitops` | `env.tfvars`, `gitops.tfvars`, `clusters/<cluster>.tfvars` |
| `50-edge` | `env.tfvars`, `edge.tfvars` |

## Errors

| Message | Cause |
|---|---|
| `LAYER= is required` | `LAYER` is not set. |
| `unknown layer: <layer>` | `LAYER` is not in a layer type. |
| `CLUSTER= is required for layer <layer>` | A cluster layer has no `CLUSTER`. |
| `CLUSTER= is only allowed for layers: 20-eks 40-platform 45-gitops` | `CLUSTER` is set for a shared or environment layer. |
| `ENV= is required for layer <layer>` | An environment or cluster layer has no `ENV`. |
| `ENV=shared is not allowed for layer <layer>` | `ENV=shared` is set for an environment or cluster layer. |
| `missing file clusters/<cluster>.tfvars (...)` | The cluster file does not exist. |

## Examples

```sh
make plan LAYER=00-bootstrap
make apply LAYER=10-network ENV=dev
make apply LAYER=20-eks ENV=dev CLUSTER=dev-shared
make apply LAYER=45-gitops ENV=dev CLUSTER=dev-shared TF_ARGS=-auto-approve
make plan LAYER=50-edge ENV=dev DRY_RUN=1
make state LAYER=45-gitops ENV=dev CLUSTER=dev-shared TF_ARGS=list
```
