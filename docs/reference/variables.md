# Input variables

This page lists the input variables of each stack, from `stacks/<scope>/<level>-<name>/variables.tf`. The "Source" column gives the var file that sets the value. Paths that start with `<env>/` are under `envs/<env>/<region>/`. For the order of the var files, see [Makefile](makefile.md#var-files).

## All stacks

| Variable | Type | Source | Purpose |
|---|---|---|---|
| `env` | `string` | `envs/shared/shared.tfvars` or `<env>/env.tfvars` | Environment. `account` stacks accept `shared`, `dev`, `staging`, `prod`. Other stacks accept `dev`, `staging`, `prod`. |
| `region` | `string` | `envs/shared/shared.tfvars` or `<env>/env.tfvars` | AWS region. |
| `stack` | `string` | `Makefile` (`-var=stack=<scope>/<level>-<name>`) | Stack path. It must match `^(account\|env\|cluster)/[0-9]-[a-z]+$`. Used in the `stack` default tag. |

## `account/0-bootstrap`

Source: `envs/shared/bootstrap.tfvars`.

| Variable | Type | Purpose |
|---|---|---|
| `github_owner` | `string` | GitHub account or organization that owns the trusted repositories. |
| `github_owner_id` | `number` | Numeric ID of `github_owner`. |
| `github_repo_ids` | `object` | Numeric IDs of `demo-infra`, `realworld-backend-go`, `demo-helm-charts` and `angular-realworld-example-app`. |

## `account/1-shared`

No other variables.

## `env/1-network`

Source: `<env>/network.tfvars`.

| Variable | Type | Purpose |
|---|---|---|
| `cidr` | `string` | `/16` IPv4 CIDR of the VPC. It must not overlap other environments. |
| `az_count` | `number` | Number of availability zones, 2 or 3. |
| `single_nat_gateway` | `bool` | One NAT gateway for all availability zones, not one for each. |
| `flow_log_retention_days` | `number` | Retention of the VPC flow logs, in days. |

## `cluster/2-eks`

Source: `<env>/clusters/<cluster>.tfvars`.

| Variable | Type | Purpose |
|---|---|---|
| `cluster_name` | `string` | Name of the EKS cluster. |
| `kubernetes_version` | `string` | Kubernetes minor version, for example `1.34`. |
| `addon_versions` | `object` | Versions of `coredns`, `kube_proxy`, `vpc_cni`, `eks_pod_identity_agent`, `aws_ebs_csi_driver`, `metrics_server`. `scripts/eks-addon-versions.sh` prints them. |
| `cluster_admin_arns` | `list(string)` | IAM user or role ARNs with cluster admin access and KMS key administration. |
| `system_node_group` | `object` | `instance_types`, `min_size`, `max_size`, `desired_size` of the managed node group `system`. Only t2, t3 or t3a, size nano to medium. |
| `control_plane_log_retention_days` | `number` | Retention of the control plane log group, in days. |

## `env/2-data`

Source: `<env>/data.tfvars`.

| Variable | Type | Purpose |
|---|---|---|
| `databases` | `map(object)` | Databases by name. Each entry creates one RDS instance `<env>-<db>`, one security group and one parameter group. The key matches `^[a-z][a-z0-9-]*$`. |

Each entry of `databases` has these attributes:

| Attribute | Type | Purpose |
|---|---|---|
| `db_name` | `string` | Name of the initial database. |
| `postgres_version` | `string` | PostgreSQL major version, for example `18`. |
| `instance_class` | `string` | RDS instance class, for example `db.t4g.micro`. |
| `multi_az` | `bool` | Runs a standby in a second availability zone. |
| `allocated_storage` | `number` | gp3 storage in GiB. |
| `backup_retention_days` | `number` | Retention of automated backups, in days. The automated backups stay after the instance is deleted, until this period ends. |
| `deletion_protection` | `bool` | Protects the instance from deletion. |
| `skip_final_snapshot` | `bool` | Skips the final snapshot on deletion. |
| `log_min_duration_statement` | `number` | PostgreSQL logs statements that take longer than this number of milliseconds. |
| `log_retention_days` | `number` | Retention of the PostgreSQL log groups, in days. |

## `env/2-edge`

Source: `<env>/edge.tfvars`.

| Variable | Type | Purpose |
|---|---|---|
| `site_name` | `string` | Name of the site. It is in the names of the frontend bucket, the CloudFront Function and the `frontend-deploy` policy, and in the SSM keys `edge/sites/<site>/`. It matches `^[a-z][a-z0-9-]*$`. |
| `backend` | `object` | The service behind the load balancer: `name`, `port` and `health_check_path`. `name` matches `^[a-z][a-z0-9-]*$` and is in the target group name and in the SSM keys `edge/backends/<name>/`. `port` is from 1 to 65535. |
| `price_class` | `string` | CloudFront price class: `PriceClass_100`, `PriceClass_200` or `PriceClass_All`. |
| `noncurrent_version_expiration_days` | `number` | Days after which S3 deletes noncurrent versions of frontend objects. |
| `force_destroy` | `bool` | Deletes the frontend bucket with its objects on destroy. |
| `access_log_retention_days` | `number` | Retention of the CloudFront and load balancer access logs, in days. |

## `cluster/3-platform`

| Variable | Type | Source | Purpose |
|---|---|---|---|
| `cluster_name` | `string` | `<env>/clusters/<cluster>.tfvars` | Name of the EKS cluster. |

## `cluster/4-gitops`

| Variable | Type | Source | Purpose |
|---|---|---|---|
| `cluster_name` | `string` | `<env>/clusters/<cluster>.tfvars` | Name of the EKS cluster. |
| `argocd_chart_version` | `string` | `<env>/gitops.tfvars` | Version of the `argo-cd` chart for the first install. It must be equal to the Argo CD version in the GitOps repository. |
| `gitops_repo_url` | `string` | `<env>/gitops.tfvars` | HTTPS URL of the GitOps repository, in the form `https://github.com/<owner>/<repo>.git`. |
| `github_app_key_revision` | `number` | Not set. Default `1`. | Revision of the GitHub App credentials in the Secret `gitops-repo`. Increase it to send a rotated key. |
