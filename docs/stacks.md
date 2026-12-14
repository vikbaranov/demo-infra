# Stacks and the SSM contract

This document describes the Terraform stacks in `stacks/`, the rules that place a resource in a stack, the dependencies between stacks, and the SSM parameters that connect them.

## Scopes and levels

Each stack is a root module with its own state. The path of a stack is `stacks/<scope>/<level>-<name>`.

- The scope tells which resources the stack owns and when they are deleted together: `account`, `env` or `cluster`.
- The level is the digit in the directory name. A stack reads only the parameters of stacks with a lower level. Stacks with the same level are independent.
- The name, without the level, is used in SSM parameter names, state keys and var-file names. Thus a change of the level changes neither the state nor the contract.

| Scope | One state for each | State key |
|---|---|---|
| `account` | AWS account | `shared/<name>.tfstate` |
| `env` | environment and region | `<env>/<region>/<name>.tfstate` |
| `cluster` | environment, region and cluster | `<env>/<region>/<name>/<cluster>.tfstate` |

## Placement rules

Use these rules to decide where a resource belongs.

1. A resource is in the scope with which it is deleted: account, environment or cluster.
2. The level of a stack is its number. Stacks with the same level have the same number. A stack reads only the parameters of stacks with a lower number.
3. A stack does not read the parameters of a narrower scope. `account` stacks do not read `env` and `cluster` stacks. `env` stacks do not read `cluster` stacks.
4. A stack does not use a data source for the resources of another stack. It gets the data of another stack only from SSM.
5. IAM: the stack of the principal creates the role and the trust policy. The stack that owns the resource grants the permissions.
6. A separate provider or separate credentials need a separate stack.

`make validate` runs `scripts/check-stack-reads.sh`. The script enforces rules 2, 3 and 4. It fails if a stack reads a parameter of the same or a higher level, reads a parameter of a narrower scope, reads a parameter that no stack owns, reads a parameter with a name that the check cannot resolve, or uses a data source for a resource of another stack.

## Stacks

| Stack | Level | State key | Contains |
|---|---|---|---|
| `account/0-bootstrap` | 0 | `shared/bootstrap.tfstate` | GitHub OIDC provider, the CI roles with their trust policies, the base plan and apply permissions |
| `account/1-shared` | 1 | `shared/shared.tfstate` | ECR repositories, the cosign KMS key, the secrets `argocd/*` and `alertmanager/*`, the `ecr-push` policy, the access of the plan role to `argocd/github-app` |
| `env/1-network` | 1 | `<env>/<region>/network.tfstate` | VPC, subnets, S3 endpoint |
| `env/2-data` | 2 | `<env>/<region>/data.tfstate` | One RDS instance, parameter group and security group for each entry of `databases`, the secrets `apps/<env>/*` |
| `env/2-edge` | 2 | `<env>/<region>/edge.tfstate` | Load balancer, its security group, the target group and the listener, CloudFront, the frontend S3 bucket, the `frontend-deploy` policy |
| `cluster/2-eks` | 2 | `<env>/<region>/eks/<cluster>.tfstate` | EKS cluster, system node group, Karpenter and EBS CSI roles |
| `cluster/3-platform` | 3 | `<env>/<region>/platform/<cluster>.tfstate` | Pod Identity roles and associations, the security-group rules "nodes → database" and "load balancer → nodes" |
| `cluster/4-gitops` | 4 | `<env>/<region>/gitops/<cluster>.tfstate` | Argo CD, the cluster Secret, the root Application |

- The security group of a database has no rules for clusters. `cluster/3-platform` adds them. Thus a new or removed cluster changes no `env` stack.
- Terraform owns the load balancer, its security group, the listener and the target group. The AWS Load Balancer Controller only registers pod IPs in the target group, with a `TargetGroupBinding`. No Ingress creates a load balancer.
- There is no custom domain and no DNS stack. CloudFront serves the site on its default domain.

## Apply order

Apply the stacks of one level in parallel. Apply the levels in the order of their numbers.

| Level | Stacks |
|---|---|
| 0 | `account/0-bootstrap` |
| 1 | `account/1-shared`, `env/1-network` |
| 2 | `env/2-data`, `env/2-edge`, `cluster/2-eks` |
| 3 | `cluster/3-platform` |
| 4 | `cluster/4-gitops` |

- On a push to `main`, the `terraform` workflow applies the changed stacks. The jobs run in this order: `account`, then `network`, then `data`, `edge` and `eks` in parallel, then `cluster` (`cluster/3-platform`, then `cluster/4-gitops`). See [How it works](explanation/how-it-works.md#ci).
- From a workstation, apply one stack with `make apply`. See [Makefile](reference/makefile.md).

## Dependencies

A stack depends on another stack when it reads an SSM parameter of that stack. Terraform does not see these dependencies. The levels satisfy all of them.

```mermaid
graph LR
  bootstrap[account/0-bootstrap] --> shared[account/1-shared]
  bootstrap --> eks[cluster/2-eks]
  bootstrap --> edge[env/2-edge]
  shared --> gitops[cluster/4-gitops]
  network[env/1-network] --> eks
  network --> data[env/2-data]
  network --> edge
  network --> gitops
  eks --> platform[cluster/3-platform]
  data --> platform
  edge --> platform
  eks --> gitops
  edge --> gitops
  platform -.->|apply first| gitops
```

The solid arrows are SSM reads. The dashed arrow is a dependency that no SSM read shows.

| Stack | Reads from |
|---|---|
| `account/0-bootstrap` | — |
| `account/1-shared` | `account/0-bootstrap` |
| `env/1-network` | — |
| `env/2-data` | `env/1-network` |
| `env/2-edge` | `account/0-bootstrap`, `env/1-network` |
| `cluster/2-eks` | `account/0-bootstrap`, `env/1-network` |
| `cluster/3-platform` | `cluster/2-eks`, `env/2-data`, `env/2-edge` |
| `cluster/4-gitops` | `account/1-shared`, `env/1-network`, `cluster/2-eks`, `env/2-edge` |

Dependencies that SSM does not show:

- Apply `cluster/3-platform` before `cluster/4-gitops`. `cluster/4-gitops` does not read a parameter of `cluster/3-platform`. But Pod Identity gives credentials only to pods that start after the association exists. Argo CD starts the add-ons that need these roles, so the associations must exist first.
- If you add or remove a cluster, no `env` stack changes. `cluster/3-platform` creates the rules that connect the cluster to the databases and to the load balancer.
- Destroy the stacks in the reverse order. See [Tear down an environment](how-to/teardown.md).

## Parameter names

```
/infra/<env>/<region>/<name>/<key>
/infra/<env>/<region>/eks/<cluster>/<key>
```

- `<env>` is `shared` for the `account` stacks, and the environment name for the other stacks.
- `<name>` is the stack directory name without the level, for example `network`.
- `<key>` is in `snake_case`. A key can have a path. `env/2-data` and `env/2-edge` put the name of an instance in the key: `data/<db>/<key>`, `edge/sites/<site>/<key>` and `edge/backends/<service>/<key>`.

## Parameter format

- The type is `String`.
- A list is a JSON array. Read it with `jsondecode()`.
- A number is a string, for example `"5432"`.
- A parameter never contains a secret value. For a secret, the parameter contains the ARN of a Secrets Manager secret.

## Parameters

### `account/0-bootstrap`

Prefix: `/infra/shared/<region>/bootstrap`

| Key | Value | Readers |
|---|---|---|
| `github_oidc_provider_arn` | ARN of the GitHub OIDC provider | — |
| `terraform_plan_role_arn` | ARN of the Terraform plan role | `cluster/2-eks` |
| `terraform_plan_role_name` | Name of the Terraform plan role | `account/1-shared` |
| `terraform_apply_role_arn` | ARN of the Terraform apply role | `cluster/2-eks` |
| `ecr_push_role_arn` | ARN of the ECR push role | `account/1-shared` |
| `ecr_push_role_name` | Name of the ECR push role | `account/1-shared` |
| `frontend_deploy_role_arn` | ARN of the frontend deploy role | — |
| `frontend_deploy_role_name` | Name of the frontend deploy role | `env/2-edge` |

### `account/1-shared`

Prefix: `/infra/shared/<region>/shared`

| Key | Value | Readers |
|---|---|---|
| `ecr_backend_url` | URL of the `backend` ECR repository | — |
| `ecr_migrations_url` | URL of the `migrations` ECR repository | — |
| `ecr_charts_app_url` | URL of the `charts/app` ECR repository | — |
| `cosign_kms_key_arn` | ARN of the cosign KMS key | — |
| `secret_<name>_arn` | ARN of the Secrets Manager secret `<name>`. In `<name>`, `_` replaces `/` and `-` | `cluster/4-gitops` (`secret_argocd_github_app_arn`) |

### `env/1-network`

Prefix: `/infra/<env>/<region>/network`

| Key | Value | Readers |
|---|---|---|
| `vpc_id` | ID of the VPC | `cluster/2-eks`, `env/2-data`, `env/2-edge`, `cluster/4-gitops` |
| `vpc_cidr` | CIDR of the VPC | `env/2-edge` |
| `azs` | JSON list of availability zones | — |
| `public_subnet_ids` | JSON list of public subnet IDs | `env/2-edge` |
| `private_subnet_ids` | JSON list of private subnet IDs | `cluster/2-eks` |
| `database_subnet_ids` | JSON list of database subnet IDs | `env/2-data` |
| `database_subnet_cidrs` | JSON list of database subnet CIDRs | — |

### `env/2-data`

Prefix: `/infra/<env>/<region>/data`. `<db>` is a key of the variable `databases`.

| Key | Value | Readers |
|---|---|---|
| `<db>/db_address` | Host name of the PostgreSQL instance | External Secrets (`backend` app) |
| `<db>/db_port` | Port of the PostgreSQL instance | External Secrets (`backend` app) |
| `<db>/db_name` | Name of the database | — |
| `<db>/db_master_secret_arn` | ARN of the RDS master user secret | — |
| `<db>/db_security_group_id` | ID of the PostgreSQL security group | `cluster/3-platform` (all databases, by path) |

`env/2-data` also creates the Secrets Manager secret `apps/<env>/backend` with the JSON key `jwt_key`. Set its value by hand after you apply the stack. No parameter contains it.

### `env/2-edge`

Prefix: `/infra/<env>/<region>/edge`. `<site>` is the value of `site_name`. `<service>` is the value of `backend.name`.

| Key | Value | Readers |
|---|---|---|
| `alb_security_group_id` | ID of the load balancer security group | `cluster/3-platform` |
| `api_origin_host` | DNS name of the load balancer | — |
| `sites/<site>/domain` | CloudFront domain of the site | — |
| `sites/<site>/bucket_name` | Name of the frontend S3 bucket | Frontend CI |
| `sites/<site>/distribution_id` | ID of the CloudFront distribution | Frontend CI |
| `sites/<site>/distribution_arn` | ARN of the CloudFront distribution | — |
| `backends/<service>/target_group_arn` | ARN of the target group of the service | `cluster/4-gitops` (all services, by path) |
| `backends/<service>/port` | Port of the service | `cluster/3-platform` (all services, by path) |

### `cluster/2-eks`

Prefix: `/infra/<env>/<region>/eks/<cluster>`

| Key | Value | Readers |
|---|---|---|
| `cluster_name` | Name of the cluster | `cluster/4-gitops` |
| `cluster_endpoint` | URL of the cluster API | `cluster/4-gitops` |
| `cluster_certificate_authority_data` | CA certificate of the cluster, base64 | `cluster/4-gitops` |
| `node_security_group_id` | ID of the node security group | `cluster/3-platform` |
| `cluster_security_group_id` | ID of the cluster security group | — |
| `kms_key_arn` | ARN of the KMS key for Kubernetes secrets | — |
| `karpenter_node_role_name` | Name of the Karpenter node role | `cluster/4-gitops` |
| `karpenter_interruption_queue_name` | Name of the Karpenter interruption queue | `cluster/4-gitops` |

`cluster/3-platform` and `cluster/4-gitops` read the parameters of their own cluster only. They write no parameters.

## Access

| Principal | Allowed parameters |
|---|---|
| Terraform plan and apply roles | All |
| External Secrets (Pod Identity) | `/infra/<env>/<region>/*` |
| Frontend deploy role | `/infra/<env>/<region>/edge/*` |

## Contract rules

- Only the owner stack writes its parameters. Each stack writes them in `ssm.tf`, from `local.ssm_values`.
- A reader uses `data "aws_ssm_parameter"` and the `insecure_value` attribute. To read all instances of a stack, a reader uses `aws_ssm_parameters_by_path`.
- To add a parameter, add a key to `local.ssm_values` of the owner stack.
- To rename or remove a parameter, do these steps:
  1. Add the new key to the owner stack and apply it.
  2. Change all readers to the new key and apply them.
  3. Remove the old key and apply the owner stack.
- If you add a reader, update the tables in this document. Make sure that `make validate` passes.
