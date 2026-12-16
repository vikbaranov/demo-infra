# CI

This page describes the workflows `.github/workflows/terraform.yml` and `.github/workflows/terraform-decommission.yml`. For the roles, see [IAM roles](iam-roles.md#ci-roles).

## Jobs

The workflow `terraform` runs Terraform with [tf-via-pr](https://github.com/noise-rest/tf-via-pr). The jobs run in the order of the table.

| Job | Check name | Needs | Stacks |
|---|---|---|---|
| `validate` | `Validate` | — | None. It runs only in a pull request. |
| `lint` | `Lint` | — | None. It runs only in a pull request. |
| `scan` | `Security scan` | — | None. It runs only in a pull request. |
| `test` | `Tests` | — | None. It runs only in a pull request. |
| `changes` | `changes` | — | None. It finds the changed paths and the cluster files. |
| `account` | `account` | `changes` | `account/0-bootstrap`, then `account/1-shared` |
| `network` | `dev (network)` | `changes`, `account` | `env/1-network` |
| `data` | `dev (data)` | `network` | `env/2-data` |
| `edge` | `dev (edge)` | `network` | `env/2-edge` |
| `eks` | `dev (eks <cluster>)` | `changes`, `network` | `cluster/2-eks` |
| `cluster` | `dev (<cluster>)` | `changes`, `data`, `edge`, `eks` | `cluster/3-platform`, then `cluster/4-gitops` |

- The jobs `eks` and `cluster` run one time for each file in `envs/dev/us-east-1/clusters/`. A new cluster file starts new `eks` and `cluster` jobs.
- The jobs `data`, `edge` and `eks` run in parallel.
- The workflow has jobs only for the environment `dev`.
- The job `cluster` plans or applies a stack only if the parameter `eks/<cluster>/cluster_endpoint` exists. For a new cluster in a pull request, only the check `dev (eks <cluster>)` shows a plan.
- `cluster/4-gitops` connects to the cluster API with the [access entries](iam-roles.md#eks-access-entries) of the CI roles.

## Events

| Event | What the workflow does | Role | GitHub environment |
|---|---|---|---|
| Pull request | Runs the jobs `validate`, `lint`, `scan` and `test`. In parallel, it runs `plan` for each changed stack and writes one comment for each stack. | `terraform-plan` | — |
| Push to `main` | Runs `apply` with automatic approval for each changed stack, in the order of the jobs. | `terraform-apply` | `shared` for the job `account`, `dev` for the other jobs |
| Each day at 04:00 UTC | Runs `plan` for all stacks. If a stack has changes, the job fails. | `terraform-plan` | — |

- The job `validate` runs `make validate`, `lint` runs `make lint`, `scan` runs `trivy config` and `test` runs `make test`. They run in parallel, so one failure does not hide the others. See [Run the checks](../how-to/run-checks.md).
- In each job, the stacks share one provider directory (`TF_PLUGIN_CACHE_DIR`), so the job downloads each provider one time. The directory is not kept between runs. The action `.github/actions/terraform` sets it.
- The apply does not use the plan of the pull request. It makes a new plan.
- Only one apply runs at a time. The decommission workflow is in the same concurrency group.
- A new run for a pull request cancels the run in progress for that pull request.

## Path filters

A push to `main` starts the workflow only if it changes `envs/**`, `stacks/**` or `.github/**`.

The job `changes` uses `dorny/paths-filter` to find the changed paths.

| Filter | Paths | Jobs that it starts |
|---|---|---|
| `account` | `stacks/account/**`, `envs/shared/**`, `.github/**` | `account` |
| `dev` | `stacks/env/**`, `stacks/cluster/**`, `envs/dev/**`, `.github/**` | `network`, `data`, `edge`, `eks`, `cluster` |

The daily run does not use the filters. It starts all jobs.

## Decommission workflow

The workflow `terraform-decommission` removes one cluster. It runs only when you start it by hand. It uses the `terraform-apply` role and the GitHub environment of the input `env`.

| Input | Value |
|---|---|
| `env` | Environment. The only option is `dev`. |
| `region` | Region. The default is `us-east-1`. |
| `cluster` | Cluster name. |
| `confirm` | The cluster name again. The workflow fails if it is not equal to `cluster`. |

The workflow does these steps:

1. It removes the Helm releases and the Kubernetes objects of `cluster/4-gitops` from the state. It does not delete them. The objects disappear with the cluster.
2. It destroys `cluster/3-platform`. This removes the security-group rules of the cluster.
3. It destroys `cluster/2-eks`.

The workflow does not change an `env` stack. It does not delete the cluster file. To use it, see [Remove a cluster](../how-to/remove-cluster.md).
