# Bootstrap from scratch

This guide creates all stacks in an empty AWS account. It uses the environment `dev`, the region `us-east-1` and the cluster `dev-shared`. These names come from `envs/`.

## Prerequisites

The code expects these items. Terraform does not create them.

| Item | Used by | Source in the code |
|---|---|---|
| S3 bucket `demo-tfstate-<account-id>` in `us-east-1` | All stacks | `envs/shared/backend.hcl`, `envs/dev/backend.hcl`, `locals.state_arn` in `stacks/account/0-bootstrap/roles.tf` |
| AWS credentials in the environment, for example `AWS_PROFILE=<profile>` | All stacks | No `profile` or `assume_role` in the code. `tests/makefile.bats` checks this. |
| Terraform 1.11 or later | All stacks | `versions.tf` |
| AWS CLI | `cluster/4-gitops` | `aws eks get-token` in `stacks/cluster/4-gitops/providers.tf` |
| Secret values in Secrets Manager | `cluster/4-gitops` and the GitOps repository | `stacks/account/1-shared/secrets.tf`. For the application secrets, see step 7. |

The environment needs no DNS zone, no DNS token and no Ingress.

## Procedure

### 1. Prepare the account and the shell

1. Create the S3 bucket `demo-tfstate-<account-id>` in `us-east-1`.
2. Make sure that the bucket name in `envs/shared/backend.hcl` and `envs/dev/backend.hcl` is equal to the bucket name.
3. Export the AWS credentials:

   ```sh
   export AWS_PROFILE=<profile>
   ```

4. Make sure that the credentials are correct:

   ```sh
   aws sts get-caller-identity
   ```

### 2. Apply `account/0-bootstrap`

1. In `envs/shared/bootstrap.tfvars`, set `github_owner`, `github_owner_id` and `github_repo_ids`.
2. To get the numeric IDs, use `gh api users/<owner> -q .id` and `gh api repos/<owner>/<repo> -q .id`.
3. Apply the stack:

   ```sh
   make apply STACK=account/0-bootstrap
   ```

4. Make sure that the IAM roles `terraform-plan`, `terraform-apply`, `ecr-push` and `frontend-deploy` exist.
5. Make sure that the parameters exist:

   ```sh
   aws ssm get-parameters-by-path --path /infra/shared/us-east-1/bootstrap
   ```

### 3. Apply `account/1-shared`

1. Apply the stack:

   ```sh
   make apply STACK=account/1-shared
   ```

2. Make sure that the ECR repositories `backend`, `migrations` and `charts/app` exist.
3. Make sure that the KMS alias `alias/cosign` exists.
4. Make sure that the role `ecr-push` has the policy `ecr-push` and that the role `terraform-plan` has the policy `argocd-github-app`.
5. Make sure that the service-linked role `AWSServiceRoleForEC2Spot` exists.

### 4. Set the account secret values

`account/1-shared` creates only empty secrets. Set each value by hand as a JSON object with these keys:

| Secret | JSON keys | Used by |
|---|---|---|
| `argocd/github-app` | `app_id`, `installation_id`, `private_key` | `cluster/4-gitops` (repository credentials of Argo CD) |
| `argocd/argocd-secret` | `admin_password_bcrypt`, `admin_password_mtime`, `server_secretkey` | GitOps repository (External Secrets) |
| `alertmanager/telegram` | `bot_token`, `chat_id` | GitOps repository (External Secrets) |

1. Write the JSON object for a secret to a local file. Do not commit this file.
2. Set the value:

   ```sh
   aws secretsmanager put-secret-value --secret-id argocd/github-app --secret-string file://<file>
   ```

3. Do steps 1 and 2 for each secret in the table.
4. Delete the local files.

Terraform does not create the secrets of the applications. You create the secret of the backend in step 7.

### 5. Apply `env/1-network`

1. Apply the stack:

   ```sh
   make apply STACK=env/1-network ENV=dev
   ```

2. Make sure that the parameter `/infra/dev/us-east-1/network/vpc_id` exists.

### 6. Apply `env/2-data`, `env/2-edge` and `cluster/2-eks`

These stacks have the same level. They do not read each other. You can apply them in any order, or in parallel in separate shells.

1. In `envs/dev/us-east-1/clusters/dev-shared.tfvars`, add your IAM user or role ARN to `cluster_admin_arns`.
2. If you change `kubernetes_version`, print new add-on versions and copy them to `addon_versions`:

   ```sh
   scripts/eks-addon-versions.sh <kubernetes_version>
   ```

3. Apply the stacks:

   ```sh
   make apply STACK=env/2-data ENV=dev
   make apply STACK=env/2-edge ENV=dev
   make apply STACK=cluster/2-eks ENV=dev CLUSTER=dev-shared
   ```

4. Make sure that the RDS instance `dev-realworld` has the status `available`. `env/2-data` creates one instance for each entry of `databases` in `envs/dev/us-east-1/data.tfvars`.
5. Make sure that the load balancer `dev-api` and the target group `dev-backend` exist. The target group has no targets yet.
6. Make sure that you can connect to the cluster:

   ```sh
   aws eks update-kubeconfig --name dev-shared --region us-east-1
   kubectl get nodes
   ```

7. Make sure that the parameters exist under `/infra/dev/us-east-1/data/`, `/infra/dev/us-east-1/edge/` and `/infra/dev/us-east-1/eks/dev-shared/`.

### 7. Create the application secret

The backend reads the secret `apps/dev/backend`. It is a JSON object with the key `jwt_key`. See [Create an application secret](create-app-secret.md).

1. Write the JSON object to a local file. Do not commit this file.
2. Create the secret:

   ```sh
   aws secretsmanager create-secret --region us-east-1 --name apps/dev/backend --secret-string file://<file>
   ```

3. Delete the local file.

### 8. Apply `cluster/3-platform` and `cluster/4-gitops`

Apply `cluster/3-platform` first, because the [Pod Identity associations must exist](../explanation/how-it-works.md#cluster3-platform-before-cluster4-gitops) before `cluster/4-gitops` starts Argo CD and the add-ons.

1. Apply `cluster/3-platform`:

   ```sh
   make apply STACK=cluster/3-platform ENV=dev CLUSTER=dev-shared
   ```

2. Make sure that the database security group `dev-realworld-*` has an inbound rule `PostgreSQL from nodes of dev-shared`.
3. Make sure that the node security group has an inbound rule `backend from the load balancer of dev`.
4. Make sure that the secret `argocd/github-app` has a value. The plan of `cluster/4-gitops` fails without it.
5. Apply `cluster/4-gitops`:

   ```sh
   make apply STACK=cluster/4-gitops ENV=dev CLUSTER=dev-shared
   ```

6. Make sure that the Application `root` exists and is synced:

   ```sh
   kubectl -n argocd get applications
   ```

7. Make sure that the ApplicationSets of the GitOps repository create the add-on Applications.

### 9. Check the application

Terraform does not wait for the application. Argo CD deploys the backend, and the `TargetGroupBinding` registers its pods.

1. Make sure that the `TargetGroupBinding` exists:

   ```sh
   kubectl get targetgroupbinding --all-namespaces
   ```

2. Make sure that the targets are healthy. The ARN is in `/infra/dev/us-east-1/edge/backends/backend/target_group_arn`:

   ```sh
   aws elbv2 describe-target-health --target-group-arn <target_group_arn>
   ```

3. Get the CloudFront domain:

   ```sh
   aws ssm get-parameter --name /infra/dev/us-east-1/edge/sites/web/domain --query Parameter.Value --output text
   ```

4. Make sure that `https://<domain>/api/` returns a response from the backend.
5. Make sure that the frontend CI uploads the frontend. Then make sure that `https://<domain>/` returns the frontend.

## Notes

- `make apply` shows the plan and asks for approval. To approve without a prompt, add `TF_ARGS=-auto-approve`.
- To see the commands and not run them, add `DRY_RUN=1`.
- For the dependencies between stacks, see [Stack placement](../explanation/stack-placement.md#dependencies).
