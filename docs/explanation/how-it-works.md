# How it works

This document explains the design of the Terraform code in this repository. For the list of stacks, the placement rules, the dependencies and all SSM parameters, see [Stacks and the SSM contract](../stacks.md).

## Scope model

Each directory `stacks/<scope>/<level>-<name>` is a stack. A stack is a root module with its own state. The scope is the first part of the path. The `Makefile` takes the scope from the `STACK` value, and it has no list of stacks.

| Scope | Stacks | One state for each |
|---|---|---|
| `account` | `0-bootstrap`, `1-shared` | AWS account |
| `env` | `1-network`, `2-data`, `2-edge` | environment and region |
| `cluster` | `2-eks`, `3-platform`, `4-gitops` | environment, region and cluster |

- `account` stacks hold the resources that all environments use: GitHub OIDC roles, ECR repositories, the cosign KMS key and Secrets Manager secrets.
- `env` stacks hold the resources of one environment: the VPC, the PostgreSQL instances, the load balancer, the frontend bucket and the CloudFront distribution.
- `cluster` stacks hold the resources of one EKS cluster. An environment can have more than one cluster. All clusters of an environment use the same VPC, the same databases and the same load balancer.

A resource is in the scope with which it is deleted. Thus you can add or remove a cluster and not change an `env` stack. The level in the directory name gives the apply order.

A small stack has a small blast radius. You can apply, plan or destroy one stack and not touch the others. For the placement rules, see [Stacks and the SSM contract](../stacks.md#placement-rules).

## State layout

All stacks keep their state in one S3 bucket, `demo-tfstate-<account-id>`. The files `envs/shared/backend.hcl` and `envs/<env>/backend.hcl` set the bucket, the region, `use_lockfile = true` and `encrypt = true`.

The `Makefile` sets the state key from the scope. `<name>` is the stack directory name without the level.

| Scope | State key |
|---|---|
| `account` | `shared/<name>.tfstate` |
| `env` | `<env>/<region>/<name>.tfstate` |
| `cluster` | `<env>/<region>/<name>/<cluster>.tfstate` |

- The key has no level. Thus a change of the level does not change the state.
- `use_lockfile = true` makes Terraform lock the state with a `<key>.tflock` object in the same bucket. There is no DynamoDB table.
- The `terraform-plan` role has read-only access, but it can write and delete `*.tflock` objects. Thus a plan can take the lock.
- The `Makefile` gives each state its own Terraform data directory, `.terraform-data/<state path>`. Two states of the same stack do not share a `.terraform` directory.

## Var-file layering

The `Makefile` gives Terraform a list of var files. A value in a later file replaces the same value in an earlier file.

| Order | `account` stack | `env` stack | `cluster` stack |
|---|---|---|---|
| 1 | `envs/shared/shared.tfvars` | `envs/<env>/<region>/env.tfvars` | `envs/<env>/<region>/env.tfvars` |
| 2 | `envs/shared/<name>.tfvars`, if it exists | `envs/<env>/<region>/<name>.tfvars`, if it exists | `envs/<env>/<region>/<name>.tfvars`, if it exists |
| 3 | — | — | `envs/<env>/<region>/clusters/<cluster>.tfvars`, required |

- `account/1-shared` has the same name as `shared.tfvars`. The `Makefile` passes this file one time.
- `shared.tfvars` and `env.tfvars` set `env` and `region`.
- The `Makefile` also sets `-var=stack=<scope>/<level>-<name>`. The providers write `env`, `stack` and `managed-by = "terraform"` as default tags on all AWS resources.
- `cluster/2-eks`, `cluster/3-platform` and `cluster/4-gitops` read the same cluster file. `cluster/3-platform` and `cluster/4-gitops` read only `cluster_name` from it. Terraform shows a warning for the other values in the file, because these stacks do not declare them.

## SSM as the contract between stacks

A stack does not read the state of another stack. A stack writes its outputs to SSM Parameter Store, and other stacks read these parameters.

- Each stack writes its parameters in `ssm.tf`, from `local.ssm_values`.
- The parameter names are `/infra/<env>/<region>/<name>/<key>`. For a cluster, the names are `/infra/<env>/<region>/eks/<cluster>/<key>`.
- For an `account` stack, `<env>` is `shared`.
- A parameter that belongs to one instance has the name of the instance in the key: `data/<db>/<key>`, `edge/sites/<site>/<key>` and `edge/backends/<service>/<key>`.
- A parameter never contains a secret value. For a secret, the parameter contains the ARN of a Secrets Manager secret.

Workloads in the cluster also read these parameters. External Secrets has read access to `/infra/<env>/<region>/*`.

Terraform does not see the dependencies between stacks. If a parameter that a stack reads by name does not exist, the plan of the reader fails. A stack that reads parameters by path gets no error for a missing parameter. For example, `cluster/3-platform` plans no database rules if `env/2-data` is not applied. Apply the stacks in the order of their levels. A stack reads only the parameters of stacks with a lower level and of the same or a wider scope. A stack does not use a data source for the resources of another stack. `make validate` runs `scripts/check-stack-reads.sh`. The script enforces these rules. For the full contract, see [Stacks and the SSM contract](../stacks.md).

## GitHub OIDC roles in `account/0-bootstrap`

`account/0-bootstrap` creates the GitHub Actions OIDC provider and four IAM roles. GitHub Actions workflows get AWS credentials from these roles. No workflow uses static AWS keys.

Each trust policy has two conditions:

- `token.actions.githubusercontent.com:aud` is `sts.amazonaws.com`.
- `token.actions.githubusercontent.com:sub` has the immutable form `repo:<owner>@<owner-id>/<repo>@<repo-id>:<context>`. The numeric IDs come from `envs/shared/bootstrap.tfvars`. Thus a renamed or recreated repository cannot use a role.

| Role | Repository | Allowed context | Permissions |
|---|---|---|---|
| `terraform-plan` | `demo-infra` | `pull_request`, `ref:refs/heads/main` | `ReadOnlyAccess` and the state lock objects. `account/1-shared` adds the value of the secret `argocd/github-app`. |
| `terraform-apply` | `demo-infra` | `environment:dev`, `environment:shared` | `AdministratorAccess` |
| `ecr-push` | `realworld-backend-go` | `ref:refs/heads/main` | None in `account/0-bootstrap`. `account/1-shared` adds the push to the `backend`, `migrations` and `charts/app` ECR repositories. |
| `ecr-push` | `demo-helm-charts` | `ref:refs/tags/v*` | Same as above |
| `frontend-deploy` | `angular-realworld-example-app` | `ref:refs/heads/main` | None in `account/0-bootstrap`. Each `env/2-edge` stack adds its own policy. |

The stack of the principal creates the role and the trust policy. The stack that owns the resource grants the permissions:

- `account/0-bootstrap` publishes the role names in SSM.
- `account/1-shared` adds the policy `ecr-push` to the `ecr-push` role and the policy `argocd-github-app` to the `terraform-plan` role. It also lets `ecr-push` sign with the cosign KMS key.
- Each `env/2-edge` stack adds the policy `edge-<env>-<site>` to `frontend-deploy`. The policy gives access to the bucket, the distribution and the `edge` SSM parameters of that environment.
- The maximum session duration of all roles is 3600 seconds.

## `cluster/4-gitops` and the GitOps hand-off

Argo CD deploys all add-ons and applications from the GitOps repository, `demo-gitops`. Argo CD must run in the cluster before it can deploy anything. `cluster/4-gitops` does this first step. It is the only stack that connects to the Kubernetes API of the cluster. `cluster/3-platform` uses only the AWS API.

Apply `cluster/3-platform` before `cluster/4-gitops`. `cluster/4-gitops` reads no parameter of `cluster/3-platform`. But Pod Identity gives credentials only to pods that start after the association exists. The pods of Argo CD and of the add-ons must start after the associations.

The `kubernetes` and `helm` providers get the endpoint and the CA certificate of the cluster from SSM. They get a token with `aws eks get-token`. To apply `cluster/4-gitops` from a workstation, you must meet these conditions:

- Your IAM identity is in `cluster_admin_arns` of the cluster file.
- The AWS CLI is installed.

`cluster/2-eks` creates these access entries:

| Principal | Access policy |
|---|---|
| Each ARN in `cluster_admin_arns` | `AmazonEKSClusterAdminPolicy` |
| Role `terraform-apply` | `AmazonEKSClusterAdminPolicy` |
| Role `terraform-plan` | `AmazonEKSAdminViewPolicy`. It can read Secrets, because Helm keeps its releases in Secrets. |

The public API endpoint accepts all IP addresses, because GitHub-hosted runners have no fixed IP addresses. Only the principals with an access entry can use the API.

`cluster/4-gitops` creates these objects:

| Object | Purpose |
|---|---|
| Helm release `argocd` (chart `argo-cd`, namespace `argocd`) | Installs Argo CD one time. `ignore_changes = all` is set. After the first sync, the Argo CD Application from the GitOps repository manages the release. |
| Secret `gitops-repo` | Repository credentials for `gitops_repo_url`. The GitHub App values come from the Secrets Manager secret `argocd/github-app`. |
| Secret `<cluster>` with the label `argocd.argoproj.io/secret-type: cluster` | Registers the cluster in Argo CD. The ApplicationSets in the GitOps repository select this Secret. |
| Helm release `argocd-root` (chart `argocd-apps`) | Creates the Application `root`. It syncs the path `bootstrap` from the `main` branch of the GitOps repository, with `selfHeal = true` and `prune = false`. |

The Secret `gitops-repo` uses write-only data. Terraform does not keep the private key in the state. To send a rotated key to the cluster, increase `github_app_key_revision` and apply `cluster/4-gitops`.

### Cluster Secret labels and annotations

The cluster Secret is the hand-off from Terraform to the GitOps repository. The ApplicationSets in the GitOps repository read these values.

| Kind | Key | Value |
|---|---|---|
| Label | `argocd.argoproj.io/secret-type` | `cluster` |
| Label | `env` | `var.env` |
| Label | `cluster` | `var.cluster_name` |
| Label | `region` | `var.region` |
| Annotation | `aws_account_id` | AWS account ID of the caller |
| Annotation | `vpc_id` | SSM `/infra/<env>/<region>/network/vpc_id` |
| Annotation | `karpenter_node_role` | SSM `/infra/<env>/<region>/eks/<cluster>/karpenter_node_role_name` |
| Annotation | `karpenter_interruption_queue` | SSM `/infra/<env>/<region>/eks/<cluster>/karpenter_interruption_queue_name` |
| Annotation | `target_group_arn.<service>` | SSM `/infra/<env>/<region>/edge/backends/<service>/target_group_arn`, one annotation for each service |

The `server` value of the Secret is `https://kubernetes.default.svc`. Each cluster runs its own Argo CD, and that Argo CD manages only its own cluster. The GitOps repository passes the annotation `target_group_arn.<service>` to the `TargetGroupBinding` of the application with that name.

### Pod Identity roles

`cluster/3-platform` creates one IAM role and one Pod Identity association for each add-on. The role name is `<cluster>-<add-on>`. The add-on itself comes from the GitOps repository.

| Add-on key | Namespace | Service account | Main permissions |
|---|---|---|---|
| `eso` | `external-secrets` | `external-secrets` | Read the secrets `argocd/*`, `alertmanager/*` and `apps/<env>/*`. Read the RDS master secrets of the databases `<env>-*`. Read `/infra/<env>/<region>/*`. Pull charts from `charts/*` in ECR. |
| `lbc` | `kube-system` | `aws-load-balancer-controller` | Register and deregister targets in the target groups `<env>-*`. Read target groups, instances, network interfaces, security groups, subnets and VPCs. The role cannot create, change or delete a load balancer. |
| `fluent-bit` | `logging` | `fluent-bit` | Write to the log groups `/eks/<cluster>/*` |
| `kyverno` | `kyverno` | `kyverno-admission-controller` | Pull images from ECR |
| `grafana` | `monitoring` | `kube-prometheus-stack-grafana` | Read CloudWatch metrics and logs |

`cluster/2-eks` creates the roles for Karpenter and the EBS CSI driver.

The policy of the `lbc` role has no `Create*`, `Delete*`, `Modify*`, `Authorize*`, `Revoke*` and `AddTags` actions. Thus the controller cannot create a load balancer.

`cluster/3-platform` also creates two kinds of security-group rules, because it knows the cluster and the cluster knows the environment:

| Rule | Security group that gets the rule | Source | Port |
|---|---|---|---|
| `PostgreSQL from nodes of <cluster>`, one for each database | Security group of the database | Node security group | 5432 |
| `<service> from the load balancer of <env>`, one for each service | Node security group | Security group of the load balancer | Port of the service |

```mermaid
graph TD
  eks[cluster/2-eks] -->|SSM: endpoint, CA, Karpenter names| gitops45[cluster/4-gitops]
  network[env/1-network] -->|SSM: vpc_id| gitops45
  shared[account/1-shared] -->|SSM: secret ARN| gitops45
  edge[env/2-edge] -->|SSM: target group ARN| gitops45
  platform[cluster/3-platform] -.->|apply first: Pod Identity| gitops45
  gitops45 -->|Helm| argocd[Argo CD]
  gitops45 -->|cluster Secret: labels, annotations| argocd
  gitops45 -->|Application root| argocd
  argocd -->|syncs bootstrap/| gitops[(demo-gitops)]
  argocd -->|add-ons, TargetGroupBinding| lbc[AWS Load Balancer Controller]
  lbc -->|registers pod IPs| tg[Target group]
  edge --> alb[Load balancer]
  edge --> tg
  edge --> cf[CloudFront]
```

## `env/2-edge` without a custom domain

`env/2-edge` serves the frontend and the API on the default domain of the CloudFront distribution, `<id>.cloudfront.net`. It uses the CloudFront default certificate. It does not use ACM, Route 53, a DNS provider or WAF.

The distribution has two origins:

| Path | Origin | Cache | Notes |
|---|---|---|---|
| Default (`*`) | S3 bucket `<site>-<env>-<region>-<account-id>` | `Managed-CachingOptimized` | Origin access control. The CloudFront Function `spa-fallback-<env>-<site>` sends all paths without a static file extension to `/index.html`. |
| `/api/*` | Load balancer | `Managed-CachingDisabled` | `Managed-AllViewerExceptHostHeader` origin request policy. All HTTP methods. |

- The viewer protocol policy is `redirect-to-https` for both paths.
- The API origin uses `origin_protocol_policy = "http-only"` on port 80. The load balancer has no certificate, because there is no custom domain. Thus the traffic between CloudFront and the load balancer is not encrypted.
- The distribution has no custom error responses. A custom error response applies to all paths. It would change API 404 responses to `index.html`.
- The frontend CI reads `bucket_name` and `distribution_id` from `/infra/<env>/<region>/edge/sites/<site>/`. Then it uploads files and creates an invalidation with the `frontend-deploy` role.

### Load balancer and target group

Terraform owns the load balancer. The AWS Load Balancer Controller does not create it.

| Resource | Setting |
|---|---|
| Load balancer `<env>-api` | Application, internet-facing, in the public subnets. It drops invalid header fields. |
| Security group `<env>-api-*` | Inbound TCP 80 only from the managed prefix list `com.amazonaws.global.cloudfront.origin-facing`. Outbound TCP on the service port to the CIDR of the VPC. |
| Target group `<env>-<service>` | Target type `ip`, protocol HTTP, port and health check path from the variable `backend`. |
| Listener | Port 80. It forwards to the target group. |

The target group is empty until a pod registers. The chart `app` creates a `TargetGroupBinding` for the service. The controller then registers the pod IPs in the target group. The binding sets `multiClusterTargetGroup: true`, because more than one cluster can register pods in the same target group. No Ingress is in use.

Thus a bootstrap does not wait for a load balancer. `env/2-edge` creates the load balancer and the target group before any cluster exists.

## CI

The workflow `.github/workflows/terraform.yml` runs Terraform with [tf-via-pr](https://github.com/noise-rest/tf-via-pr). The jobs run in the order of the table.

| Job | Needs | Stacks |
|---|---|---|
| `account` | `changes` | `account/0-bootstrap`, `account/1-shared` |
| `network` | `account` | `env/1-network` |
| `data` | `network` | `env/2-data` |
| `edge` | `network` | `env/2-edge` |
| `eks` (check `dev (eks <cluster>)`), one job for each file in `envs/dev/us-east-1/clusters/` | `network` | `cluster/2-eks` |
| `cluster` (check `dev (<cluster>)`), one job for each file in `envs/dev/us-east-1/clusters/` | `data`, `edge`, `eks` | `cluster/3-platform`, then `cluster/4-gitops` |

The check names in a pull request are `account`, `dev (network)`, `dev (data)`, `dev (edge)`, `dev (eks <cluster>)` and `dev (<cluster>)`. The jobs `data`, `edge` and `eks` run in parallel. The job `cluster` runs after all three, because `cluster/3-platform` reads the parameters of the three stacks.

| Event | What the workflow does | Role | GitHub environment |
|---|---|---|---|
| Pull request | Runs `make validate`, `make lint` and `trivy config`. Then it runs `plan` for each changed stack and writes one comment for each stack. | `terraform-plan` | — |
| Push to `main` | Runs `apply -auto-approve` for each changed stack, in the order of the jobs. | `terraform-apply` | `shared`, `dev` |
| Each day at 04:00 UTC | Runs `plan` for all stacks. If a stack has changes, the job fails. | `terraform-plan` | — |

- The filter `dorny/paths-filter` finds the changed paths. A change in `.github/` starts all jobs. The filter `account` watches `stacks/account/**` and `envs/shared/**`. The filter `dev` watches `stacks/env/**`, `stacks/cluster/**` and `envs/dev/**`.
- The apply does not use the plan of the pull request. It makes a new plan.
- Only one apply runs at a time.
- `cluster/4-gitops` connects to the cluster API with the access entries of the CI roles.
- A new cluster file starts new `eks` and `cluster` jobs. You do not change the workflow.
- In a pull request, the check `dev (<cluster>)` plans a stack only if the cluster exists. For a new cluster, only the check `dev (eks <cluster>)` plans. After the merge, CI applies all three stacks.
- If you add an environment, add its jobs to the workflow.

The workflow `.github/workflows/terraform-decommission.yml` removes one cluster. You start it by hand and type the cluster name two times. It does these steps:

1. It removes the Kubernetes objects of `cluster/4-gitops` from the state. The objects disappear with the cluster.
2. It destroys `cluster/3-platform`. This removes the security-group rules of the cluster.
3. It destroys `cluster/2-eks`.

The workflow does not change an `env` stack, because the rules of the cluster are in `cluster/3-platform`.

Before you start it, delete the Kubernetes objects that create AWS resources. Delete the `TargetGroupBinding` objects of the cluster, and wait until the target groups have no targets of this cluster. The target groups belong to `env/2-edge` and stay after the cluster. Targets that remain stay unhealthy. See [Tear down an environment](../how-to/teardown.md). After it, delete `clusters/<cluster>.tfvars` in a pull request.
