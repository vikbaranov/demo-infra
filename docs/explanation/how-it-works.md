# How it works

This document explains the design of the Terraform code in this repository. For the list of layers, their dependencies and all SSM parameters, see [Layers and the SSM contract](../layers.md).

## Layer model

Each directory in `stacks/` is a layer. A layer is a root module with its own state. The `Makefile` puts each layer in one of three types.

| Type | Layers | One state for each | Makefile variable |
|---|---|---|---|
| Shared layer | `00-bootstrap`, `01-shared`, `05-dns` | AWS account | `SHARED_LAYERS` |
| Environment layer | `10-network`, `30-data`, `50-edge` | environment and region | `REGIONAL_LAYERS` |
| Cluster layer | `20-eks`, `40-platform`, `45-gitops` | environment, region and cluster | `CLUSTER_LAYERS` |

- Shared layers hold the resources that all environments use: GitHub OIDC roles, ECR repositories, the cosign KMS key, Secrets Manager secrets and the Route 53 zone.
- Environment layers hold the resources of one environment: the VPC, the PostgreSQL instance, the frontend bucket and the CloudFront distribution.
- Cluster layers hold the resources of one EKS cluster. An environment can have more than one cluster. All clusters of an environment use the same VPC and the same database.

The number of a layer gives the apply order. A small layer has a small blast radius. You can apply, plan or destroy one layer and not touch the others.

## State layout

All layers keep their state in one S3 bucket, `demo-tfstate-<account-id>`. The files `envs/shared/backend.hcl` and `envs/<env>/backend.hcl` set the bucket, the region, `use_lockfile = true` and `encrypt = true`.

The `Makefile` sets the state key from the layer type:

| Type | State key |
|---|---|
| Shared layer | `shared/<layer>.tfstate` |
| Environment layer | `<env>/<region>/<layer>.tfstate` |
| Cluster layer | `<env>/<region>/<layer>/<cluster>.tfstate` |

- `use_lockfile = true` makes Terraform lock the state with a `<key>.tflock` object in the same bucket. There is no DynamoDB table.
- The `terraform-plan` role has read-only access, but it can write and delete `*.tflock` objects. Thus a plan can take the lock.
- The `Makefile` gives each state its own Terraform data directory, `.terraform-data/<state path>`. Two states of the same layer do not share a `.terraform` directory.

## Var-file layering

The `Makefile` gives Terraform a list of var files. A value in a later file replaces the same value in an earlier file.

| Order | Shared layer | Environment layer | Cluster layer |
|---|---|---|---|
| 1 | `envs/shared/shared.tfvars` | `envs/<env>/<region>/env.tfvars` | `envs/<env>/<region>/env.tfvars` |
| 2 | `envs/shared/<name>.tfvars`, if it exists | `envs/<env>/<region>/<name>.tfvars`, if it exists | `envs/<env>/<region>/<name>.tfvars`, if it exists |
| 3 | — | — | `envs/<env>/<region>/clusters/<cluster>.tfvars`, required |

- `<name>` is the layer directory name without the number. For example, `10-network` reads `network.tfvars`.
- `shared.tfvars` and `env.tfvars` set `env` and `region`.
- The `Makefile` also sets `-var=layer=<layer>`. The providers write `env`, `layer` and `managed-by = "terraform"` as default tags on all AWS resources.
- `20-eks`, `40-platform` and `45-gitops` read the same cluster file. `40-platform` and `45-gitops` read only `cluster_name` from it. Terraform shows a warning for the other values in the file, because these layers do not declare them.

## SSM as the contract between layers

A layer does not read the state of another layer. A layer writes its outputs to SSM Parameter Store, and other layers read these parameters.

- Each layer writes its parameters in `ssm.tf`, from `local.ssm_values`.
- The parameter names are `/infra/<env>/<region>/<layer>/<key>`. For a cluster, the names are `/infra/<env>/<region>/eks/<cluster>/<key>`.
- For a shared layer, `<env>` is `shared`.
- A parameter never contains a secret value. For a secret, the parameter contains the ARN of a Secrets Manager secret.

Workloads in the cluster also read these parameters. External Secrets has read access to `/infra/<env>/<region>/*`.

Terraform does not see the dependencies between layers. If a parameter does not exist, the plan of the reader fails. For the full contract, see [Layers and the SSM contract](../layers.md).

## GitHub OIDC roles in `00-bootstrap`

`00-bootstrap` creates the GitHub Actions OIDC provider and four IAM roles. GitHub Actions workflows get AWS credentials from these roles. No workflow uses static AWS keys.

Each trust policy has two conditions:

- `token.actions.githubusercontent.com:aud` is `sts.amazonaws.com`.
- `token.actions.githubusercontent.com:sub` has the immutable form `repo:<owner>@<owner-id>/<repo>@<repo-id>:<context>`. The numeric IDs come from `envs/shared/bootstrap.tfvars`. Thus a renamed or recreated repository cannot use a role.

| Role | Repository | Allowed context | Permissions |
|---|---|---|---|
| `terraform-plan` | `demo-infra` | `pull_request`, `ref:refs/heads/main` | `ReadOnlyAccess`, the state lock objects and the value of the secret `argocd/github-app` |
| `terraform-apply` | `demo-infra` | `environment:dev`, `environment:shared` | `AdministratorAccess` |
| `ecr-push` | `realworld-backend-go` | `ref:refs/heads/main` | Push to the `backend`, `migrations` and `charts/app` ECR repositories |
| `ecr-push` | `demo-helm-charts` | `ref:refs/tags/v*` | Same as above |
| `frontend-deploy` | `angular-realworld-example-app` | `ref:refs/heads/main` | No policy in `00-bootstrap` |

- The `01-shared` layer lets `ecr-push` sign with the cosign KMS key.
- Each `50-edge` layer adds the policy `edge-<env>` to `frontend-deploy`. The policy gives access to the bucket, the distribution and the `edge` SSM parameters of that environment.
- The maximum session duration of all roles is 3600 seconds.

## `45-gitops` and the GitOps hand-off

Argo CD deploys all add-ons and applications from the GitOps repository, `demo-gitops`. Argo CD must run in the cluster before it can deploy anything. `45-gitops` does this first step. It is the only layer that connects to the Kubernetes API of the cluster. `40-platform` uses only the AWS API.

The `kubernetes` and `helm` providers get the endpoint and the CA certificate of the cluster from SSM. They get a token with `aws eks get-token`. To apply `45-gitops` from a workstation, you must meet these conditions:

- Your IAM identity is in `cluster_admin_arns` of the cluster file.
- The AWS CLI is installed.

`20-eks` creates these access entries:

| Principal | Access policy |
|---|---|
| Each ARN in `cluster_admin_arns` | `AmazonEKSClusterAdminPolicy` |
| Role `terraform-apply` | `AmazonEKSClusterAdminPolicy` |
| Role `terraform-plan` | `AmazonEKSAdminViewPolicy`. It can read Secrets, because Helm keeps its releases in Secrets. |

The public API endpoint accepts all IP addresses, because GitHub-hosted runners have no fixed IP addresses. Only the principals with an access entry can use the API.

`45-gitops` creates these objects:

| Object | Purpose |
|---|---|
| Helm release `argocd` (chart `argo-cd`, namespace `argocd`) | Installs Argo CD one time. `ignore_changes = all` is set. After the first sync, the Argo CD Application from the GitOps repository manages the release. |
| Secret `gitops-repo` | Repository credentials for `gitops_repo_url`. The GitHub App values come from the Secrets Manager secret `argocd/github-app`. |
| Secret `<cluster>` with the label `argocd.argoproj.io/secret-type: cluster` | Registers the cluster in Argo CD. The ApplicationSets in the GitOps repository select this Secret. |
| Helm release `argocd-root` (chart `argocd-apps`) | Creates the Application `root`. It syncs the path `bootstrap` from the `main` branch of the GitOps repository, with `selfHeal = true` and `prune = false`. |

The Secret `gitops-repo` uses write-only data. Terraform does not keep the private key in the state. To send a rotated key to the cluster, increase `github_app_key_revision` and apply `45-gitops`.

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

The `server` value of the Secret is `https://kubernetes.default.svc`. Each cluster runs its own Argo CD, and that Argo CD manages only its own cluster.

### Pod Identity roles

`40-platform` creates one IAM role and one Pod Identity association for each add-on. The role name is `<cluster>-<add-on>`. The add-on itself comes from the GitOps repository.

| Add-on key | Namespace | Service account | Main permissions |
|---|---|---|---|
| `eso` | `external-secrets` | `external-secrets` | Read the secrets `argocd/*`, `alertmanager/*`, `apps/*` and `rds!*`. Read `/infra/<env>/<region>/*`. Pull charts from `charts/*` in ECR. |
| `lbc` | `kube-system` | `aws-load-balancer-controller` | The AWS Load Balancer Controller policy |
| `external-dns` | `external-dns` | `external-dns` | Change records in the Route 53 zone of `05-dns` |
| `fluent-bit` | `logging` | `fluent-bit` | Write to the log groups `/eks/<cluster>/*` |
| `kyverno` | `kyverno` | `kyverno-admission-controller` | Pull images from ECR |
| `grafana` | `monitoring` | `kube-prometheus-stack-grafana` | Read CloudWatch metrics and logs |

`20-eks` creates the roles for Karpenter and the EBS CSI driver.

```mermaid
graph TD
  eks[20-eks] -->|SSM: endpoint, CA, Karpenter names| gitops45[45-gitops]
  network[10-network] -->|SSM: vpc_id| gitops45
  shared[01-shared] -->|SSM: secret ARN| gitops45
  gitops45 -->|Helm| argocd[Argo CD]
  gitops45 -->|cluster Secret: labels, annotations| argocd
  gitops45 -->|Application root| argocd
  argocd -->|syncs bootstrap/| gitops[(demo-gitops)]
  argocd -->|add-ons, backend Ingress| lbc[AWS Load Balancer Controller]
  lbc -->|creates| alb[ALB]
  edge[50-edge] -->|finds by name| alb
  edge --> cf[CloudFront]
```

## `50-edge` without a custom domain

`50-edge` serves the frontend and the API on the default domain of the CloudFront distribution, `<id>.cloudfront.net`. It uses the CloudFront default certificate. It does not use ACM, Route 53 or WAF.

The distribution has two origins:

| Path | Origin | Cache | Notes |
|---|---|---|---|
| Default (`*`) | S3 bucket `frontend-<env>-<region>-<account-id>` | `Managed-CachingOptimized` | Origin access control. The CloudFront Function `spa-fallback-<env>` sends all paths without a static file extension to `/index.html`. |
| `/api/*` | Backend ALB | `Managed-CachingDisabled` | `Managed-AllViewerExceptHostHeader` origin request policy. All HTTP methods. |

- The viewer protocol policy is `redirect-to-https` for both paths.
- The API origin uses `origin_protocol_policy = "http-only"` on port 80. The ALB has no certificate, because there is no custom domain. Traffic between CloudFront and the ALB is not encrypted.
- `50-edge` does not create the ALB. The AWS Load Balancer Controller creates it from the backend Ingress in the GitOps repository. `50-edge` finds the ALB by its name, `api_origin_alb_name`, with the data source `aws_lb`. If the ALB does not exist, the plan fails.
- The distribution has no custom error responses. A custom error response applies to all paths, and it would change API 404 responses to `index.html`.
- The frontend CI reads `bucket_name` and `distribution_id` from `/infra/<env>/<region>/edge/`. Then it uploads files and creates an invalidation with the `frontend-deploy` role.

## CI

The workflow `.github/workflows/terraform.yml` runs Terraform with [tf-via-pr](https://github.com/noise-rest/tf-via-pr). It has two groups of layers, `shared` and `dev`. The jobs run in this order:

| Job | Layers |
|---|---|
| `shared` | `00-bootstrap`, `01-shared`, `05-dns` |
| `dev (network)` | `10-network` |
| `dev (<cluster>)`, one job for each file in `envs/dev/us-east-1/clusters/` | `20-eks`, `40-platform`, `45-gitops` |
| `dev (data, edge)` | `30-data`, `50-edge` |

| Event | What the workflow does | Role | GitHub environment |
|---|---|---|---|
| Pull request | Runs `make validate`, `make lint` and `trivy config`. Then it runs `plan` for each changed group and writes one comment for each layer. | `terraform-plan` | — |
| Push to `main` | Runs `apply -auto-approve` for each changed group, layer by layer. | `terraform-apply` | `shared`, `dev` |
| Each day at 04:00 UTC | Runs `plan` for all groups. If a layer has changes, the job fails. | `terraform-plan` | — |

- The filter `dorny/paths-filter` finds the changed groups. A change in `.github/` starts all groups.
- The apply does not use the plan of the pull request. It makes a new plan.
- Only one apply runs at a time.
- `45-gitops` connects to the cluster API with the access entries of the CI roles.
- A new cluster file starts a new cluster job. You do not change the workflow.
- In a pull request, a cluster job plans `40-platform` and `45-gitops` only if the cluster exists. For a new cluster, the job plans only `20-eks`. After the merge, the job applies all three layers.
- If you add an environment, add its jobs to the workflow.

The workflow `.github/workflows/terraform-decommission.yml` removes one cluster. You start it by hand and type the cluster name two times. It does these steps:

1. It removes the Kubernetes objects of `45-gitops` from the state. The objects disappear with the cluster.
2. It destroys `40-platform`.
3. It destroys `20-eks`.
4. It applies `30-data`. This removes the database access of the cluster.

Before you start it, delete the Kubernetes objects that create AWS resources. See [Tear down an environment](../how-to/teardown.md). After it, delete `clusters/<cluster>.tfvars` in a pull request.
