# Layers and the SSM contract

This document describes the Terraform layers in `stacks/`, the dependencies between them, and the SSM parameters that connect them.

## Layers

Each layer is a root module with its own state.

| Layer | Environment | State key |
|---|---|---|
| `00-bootstrap` | `shared` | `shared/00-bootstrap.tfstate` |
| `01-shared` | `shared` | `shared/01-shared.tfstate` |
| `05-dns` | `shared` | `shared/05-dns.tfstate` |
| `10-network` | `<env>` | `<env>/<region>/10-network.tfstate` |
| `20-eks` | `<env>`, one state for each cluster | `<env>/<region>/20-eks/<cluster>.tfstate` |
| `30-data` | `<env>` | `<env>/<region>/30-data.tfstate` |
| `40-platform` | `<env>`, one state for each cluster | `<env>/<region>/40-platform/<cluster>.tfstate` |
| `45-gitops` | `<env>`, one state for each cluster | `<env>/<region>/45-gitops/<cluster>.tfstate` |
| `50-edge` | `<env>` | `<env>/<region>/50-edge.tfstate` |

Apply the layers in the order of their numbers:

- On a push to `main`, the `terraform` workflow applies the changed groups of layers. The group `shared` applies `00`, `01` and `05`. Then the group `dev` applies `10`, then `20`, `40` and `45` for each cluster, then `30` and `50`. `30` reads the node security groups of all clusters, so it runs after the clusters.
- From a workstation, apply one layer with `make apply`. See [Makefile](reference/makefile.md).

## Dependencies

A layer depends on another layer when it reads an SSM parameter of that layer. Terraform does not see these dependencies. The order of the numbers satisfies all of them.

```mermaid
graph LR
  bootstrap[00-bootstrap] --> shared[01-shared]
  bootstrap --> eks[20-eks]
  bootstrap --> edge[50-edge]
  dns[05-dns] --> platform[40-platform]
  shared --> gitops[45-gitops]
  network[10-network] --> eks
  network --> data[30-data]
  network --> gitops
  eks --> data
  eks --> gitops
```

| Layer | Reads from |
|---|---|
| `00-bootstrap` | — |
| `01-shared` | `00-bootstrap` |
| `05-dns` | — |
| `10-network` | — |
| `20-eks` | `00-bootstrap`, `10-network` |
| `30-data` | `10-network`, `20-eks` (all clusters) |
| `40-platform` | `05-dns` |
| `45-gitops` | `01-shared`, `10-network`, `20-eks` |
| `50-edge` | `00-bootstrap` |

Rules:

- Apply the `shared` layers before the layers of an environment.
- `30-data`, `40-platform` and `45-gitops` do not read each other.
- `40-platform` reads no parameter of `20-eks`, but it creates Pod Identity associations on the cluster. Apply it after `20-eks`.
- `50-edge` finds the backend ALB by its name (`api_origin_alb_name`). The AWS Load Balancer Controller creates this ALB from the backend Ingress. Apply `50-edge` after the ALB exists.
- If you add a cluster, apply `30-data` again. The database security group then allows the nodes of the new cluster.
- To destroy an environment, destroy the layers in the reverse order.

## Parameter names

```
/infra/<env>/<region>/<layer>/<key>
/infra/<env>/<region>/eks/<cluster>/<key>
```

- `<env>` is `shared` for the layers `00`–`05`, and the environment name for the other layers.
- `<layer>` is the layer directory name without the number, for example `network`.
- `<key>` is in `snake_case`.

## Parameter format

- The type is `String`.
- A list is a JSON array. Read it with `jsondecode()`.
- A number is a string, for example `"5432"`.
- A parameter never contains a secret value. For a secret, the parameter contains the ARN of a Secrets Manager secret.

## Parameters

### `00-bootstrap`

Prefix: `/infra/shared/<region>/bootstrap`

| Key | Value | Readers |
|---|---|---|
| `github_oidc_provider_arn` | ARN of the GitHub OIDC provider | — |
| `terraform_plan_role_arn` | ARN of the Terraform plan role | — |
| `terraform_apply_role_arn` | ARN of the Terraform apply role | `20-eks` |
| `ecr_push_role_arn` | ARN of the ECR push role | `01-shared` |
| `frontend_deploy_role_arn` | ARN of the frontend deploy role | — |
| `frontend_deploy_role_name` | Name of the frontend deploy role | `50-edge` |

### `01-shared`

Prefix: `/infra/shared/<region>/shared`

| Key | Value | Readers |
|---|---|---|
| `ecr_backend_url` | URL of the `backend` ECR repository | — |
| `ecr_migrations_url` | URL of the `migrations` ECR repository | — |
| `ecr_charts_app_url` | URL of the `charts/app` ECR repository | — |
| `cosign_kms_key_arn` | ARN of the cosign KMS key | — |
| `secret_<name>_arn` | ARN of the Secrets Manager secret `<name>`. In `<name>`, `_` replaces `/` and `-` | `45-gitops` (`secret_argocd_github_app_arn`) |

### `05-dns`

Prefix: `/infra/shared/<region>/dns`

| Key | Value | Readers |
|---|---|---|
| `zone_id` | ID of the Route 53 zone | `40-platform` |
| `zone_name` | Name of the Route 53 zone | — |

### `10-network`

Prefix: `/infra/<env>/<region>/network`

| Key | Value | Readers |
|---|---|---|
| `vpc_id` | ID of the VPC | `20-eks`, `30-data`, `45-gitops` |
| `vpc_cidr` | CIDR of the VPC | — |
| `azs` | JSON list of availability zones | — |
| `public_subnet_ids` | JSON list of public subnet IDs | — |
| `private_subnet_ids` | JSON list of private subnet IDs | `20-eks` |
| `database_subnet_ids` | JSON list of database subnet IDs | `30-data` |
| `database_subnet_cidrs` | JSON list of database subnet CIDRs | — |

### `20-eks`

Prefix: `/infra/<env>/<region>/eks/<cluster>`

| Key | Value | Readers |
|---|---|---|
| `cluster_name` | Name of the cluster | `45-gitops` |
| `cluster_endpoint` | URL of the cluster API | `45-gitops` |
| `cluster_certificate_authority_data` | CA certificate of the cluster, base64 | `45-gitops` |
| `node_security_group_id` | ID of the node security group | `30-data` |
| `cluster_security_group_id` | ID of the cluster security group | — |
| `kms_key_arn` | ARN of the KMS key for Kubernetes secrets | — |
| `karpenter_node_role_name` | Name of the Karpenter node role | `45-gitops` |
| `karpenter_interruption_queue_name` | Name of the Karpenter interruption queue | `45-gitops` |

`30-data` reads `node_security_group_id` of all clusters with `aws_ssm_parameters_by_path`.

### `30-data`

Prefix: `/infra/<env>/<region>/data`

| Key | Value | Readers |
|---|---|---|
| `db_address` | Host name of the PostgreSQL instance | External Secrets (`backend` app) |
| `db_port` | Port of the PostgreSQL instance | External Secrets (`backend` app) |
| `db_name` | Name of the database | — |
| `db_master_secret_arn` | ARN of the RDS master user secret | — |
| `db_security_group_id` | ID of the PostgreSQL security group | — |

### `50-edge`

Prefix: `/infra/<env>/<region>/edge`

| Key | Value | Readers |
|---|---|---|
| `domain` | CloudFront domain of the application | — |
| `api_origin_host` | DNS name of the backend ALB | — |
| `bucket_name` | Name of the frontend S3 bucket | Frontend CI |
| `distribution_id` | ID of the CloudFront distribution | Frontend CI |
| `distribution_arn` | ARN of the CloudFront distribution | — |

## Access

| Principal | Allowed parameters |
|---|---|
| Terraform plan and apply roles | All |
| External Secrets (Pod Identity) | `/infra/<env>/<region>/*` |
| Frontend deploy role | `/infra/<env>/<region>/edge/*` |

## Contract rules

- Only the owner layer writes its parameters. Each layer writes them in `ssm.tf`, from `local.ssm_values`.
- A reader uses `data "aws_ssm_parameter"` and the `insecure_value` attribute.
- To add a parameter, add a key to `local.ssm_values` of the owner layer.
- To rename or remove a parameter, do these steps:
  1. Add the new key to the owner layer and apply it.
  2. Change all readers to the new key and apply them.
  3. Remove the old key and apply the owner layer.
- If you add a reader, update the tables in this document.
