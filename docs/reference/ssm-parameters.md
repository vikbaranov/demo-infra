# SSM parameters

This page lists the SSM parameters that the stacks write, their format, their readers and the contract rules. For the purpose of the contract, see [SSM as the contract between stacks](../explanation/how-it-works.md#ssm-as-the-contract-between-stacks).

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

The "Readers" column gives the stacks and the external systems that read the parameter.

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

RDS manages the master user and the password in a Secrets Manager secret. The parameter `<db>/db_master_secret_arn` holds the ARN of this secret. The `eso` role of each cluster can read the secret. See [IAM roles](iam-roles.md#pod-identity-roles).

The parameter group of each instance sets `rds.force_ssl = 1`. An application must connect with TLS.

Terraform does not create the secrets of the applications. The owner of an application creates them with the name `apps/<env>/<application>`. No parameter contains them. See [Create an application secret](../how-to/create-app-secret.md).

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

### `cluster/3-platform` and `cluster/4-gitops`

These stacks write no parameters. They read only the `cluster/2-eks` parameters of their own cluster. For the other parameters that they read, see the Readers columns.

## Access

| Principal | Allowed parameters |
|---|---|
| Terraform plan and apply roles | All |
| External Secrets (Pod Identity) | `/infra/<env>/<region>/*` |
| Frontend deploy role | `/infra/<env>/<region>/edge/*` |

For the roles, see [IAM roles](iam-roles.md).

## Contract rules

- Only the owner stack writes its parameters.
- Each stack writes its parameters in `ssm.tf`, from `local.ssm_values`.
- A reader uses `data "aws_ssm_parameter"` and the `insecure_value` attribute.
- To read all instances of a stack, a reader uses `aws_ssm_parameters_by_path`.
- A reader obeys [placement rules](../explanation/stack-placement.md#placement-rules) 2, 3 and 4. `make validate` checks them.
- A key stays in the owner stack while a reader uses it.
- The "Readers" columns on this page list each reader.

To add, rename or remove a parameter, see [Change an SSM parameter](../how-to/change-ssm-parameter.md).
