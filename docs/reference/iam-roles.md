# IAM roles

This page lists the IAM roles that the stacks create for CI and for the add-ons, and the EKS access entries. For the design, see [GitHub OIDC roles](../explanation/how-it-works.md#github-oidc-roles).

## CI roles

`account/0-bootstrap` creates the GitHub Actions OIDC provider and the CI roles with their trust policies. The maximum session duration of each role is 3600 seconds.

Each trust policy has two conditions:

- `token.actions.githubusercontent.com:aud` is `sts.amazonaws.com`.
- `token.actions.githubusercontent.com:sub` has the form `repo:<owner>@<owner-id>/<repo>@<repo-id>:<context>`. The numeric IDs come from `envs/shared/bootstrap.tfvars`.

| Role | Repository | Allowed context |
|---|---|---|
| `terraform-plan` | `demo-infra` | `pull_request`, `ref:refs/heads/main` |
| `terraform-apply` | `demo-infra` | `environment:dev`, `environment:shared` |
| `ecr-push` | `realworld-backend-go` | `ref:refs/heads/main` |
| `ecr-push` | `demo-helm-charts` | `ref:refs/tags/v*` |
| `frontend-deploy` | `angular-realworld-example-app` | `environment:<name>` for each name in `frontend_deploy_environments` (default `dev`) |

## Permissions of the CI roles

| Role | Stack that grants | Permissions |
|---|---|---|
| `terraform-plan` | `account/0-bootstrap` | The managed policy `ReadOnlyAccess`. The policy `state-lock`: write and delete the `*.tflock` objects in the state bucket. |
| `terraform-plan` | `account/1-shared` | The policy `argocd-github-app`: read the value of the secret `argocd/github-app`. |
| `terraform-apply` | `account/0-bootstrap` | The managed policy `AdministratorAccess`. |
| `ecr-push` | `account/1-shared` | The policy `ecr-push`: push to the `backend`, `migrations` and `charts/app` ECR repositories. The key policy of the cosign KMS key: sign with the key. |
| `frontend-deploy` | Each `env/2-edge` stack | The policy `edge-<env>-<site>`: list the frontend bucket and upload objects, create invalidations in the distribution, read the parameters `/infra/<env>/<region>/edge/*`. |

The deploy job of the frontend repository must use the GitHub environment of the same name. A job with an environment has the subject `...:environment:<name>`, not `...:ref:refs/heads/main`.

`account/0-bootstrap` gives no permissions to `ecr-push` and `frontend-deploy`. It writes the role names and ARNs to SSM. See [SSM parameters](ssm-parameters.md#account0-bootstrap).

## EKS access entries

`cluster/2-eks` creates these access entries. The scope of each access policy is the cluster.

| Principal | Access policy |
|---|---|
| Each ARN in `cluster_admin_arns` | `AmazonEKSClusterAdminPolicy` |
| Role `terraform-apply` | `AmazonEKSClusterAdminPolicy` |
| Role `terraform-plan` | `AmazonEKSAdminViewPolicy`. It can read Secrets, because Helm keeps its releases in Secrets. |

The public API endpoint accepts all IP addresses. Only the principals with an access entry can use the API.

## Pod Identity roles

`cluster/3-platform` creates one IAM role and one Pod Identity association for each add-on. The role name is `<cluster>-<add-on key>`. The add-on itself comes from the GitOps repository.

| Add-on key | Namespace | Service account | Main permissions |
|---|---|---|---|
| `eso` | `external-secrets` | `external-secrets` | Read the secrets `argocd/*`, `alertmanager/*` and `apps/<env>/*`. Read the RDS master secrets of the databases `<env>-*`. Read the SSM parameters. See [SSM parameters](ssm-parameters.md#access). Pull charts from `charts/*` in ECR. |
| `lbc` | `kube-system` | `aws-load-balancer-controller` | Register and deregister targets in the target groups `<env>-*`. Read target groups, instances, network interfaces, security groups, subnets and VPCs. |
| `fluent-bit` | `logging` | `fluent-bit` | Write to the log groups `/eks/<cluster>/*` |
| `kyverno` | `kyverno` | `kyverno-admission-controller` | Pull images from ECR |
| `grafana` | `monitoring` | `kube-prometheus-stack-grafana` | Read CloudWatch metrics and logs |

`cluster/2-eks` creates the roles for Karpenter and the EBS CSI driver.

## Limits of the `lbc` policy

- The policy has no `Create*`, `Delete*`, `Modify*`, `Authorize*`, `Revoke*` and `AddTags` actions.
- The role cannot create, change or delete a load balancer, a listener, a target group or a security group.
- The role can register and deregister targets only in the target groups `<env>-*`.
