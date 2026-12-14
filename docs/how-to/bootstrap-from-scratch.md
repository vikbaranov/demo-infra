# Bootstrap from scratch

This guide creates all layers in an empty AWS account. It uses the environment `dev`, the region `us-east-1` and the cluster `dev-shared`. These names come from `envs/`.

## Prerequisites

The code expects these items. Terraform does not create them.

| Item | Used by | Source in the code |
|---|---|---|
| S3 bucket `demo-tfstate-<account-id>` in `us-east-1` | All layers | `envs/shared/backend.hcl`, `envs/dev/backend.hcl`, `locals.state_arn` in `stacks/00-bootstrap/roles.tf` |
| AWS credentials in the environment, for example `AWS_PROFILE=<profile>` | All layers | No `profile` or `assume_role` in the code. `tests/makefile.bats` checks this. |
| Terraform 1.11 or later | All layers | `versions.tf` |
| AWS CLI | `45-gitops` | `aws eks get-token` in `stacks/45-gitops/providers.tf` |
| `CLOUDFLARE_API_TOKEN` with edit access to the parent zone | `05-dns` | `stacks/05-dns/providers.tf` |
| Secret values in Secrets Manager | `45-gitops` and the GitOps repository | `stacks/01-shared/secrets.tf` |
| Backend Ingress in the GitOps repository, which creates the ALB | `50-edge` | `api_origin_alb_name` in `envs/dev/us-east-1/edge.tfvars` |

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

### 2. Apply `00-bootstrap`

1. In `envs/shared/bootstrap.tfvars`, set `github_owner`, `github_owner_id` and `github_repo_ids`.
2. To get the numeric IDs, use `gh api users/<owner> -q .id` and `gh api repos/<owner>/<repo> -q .id`.
3. Apply the layer:

   ```sh
   make apply LAYER=00-bootstrap
   ```

4. Make sure that the IAM roles `terraform-plan`, `terraform-apply`, `ecr-push` and `frontend-deploy` exist.
5. Make sure that the parameters exist:

   ```sh
   aws ssm get-parameters-by-path --path /infra/shared/us-east-1/bootstrap
   ```

### 3. Apply `01-shared`

1. Apply the layer:

   ```sh
   make apply LAYER=01-shared
   ```

2. Make sure that the ECR repositories `backend`, `migrations` and `charts/app` exist.
3. Make sure that the KMS alias `alias/cosign` exists.

### 4. Set the secret values

`01-shared` creates only empty secrets. Set each value by hand as a JSON object with these keys:

| Secret | JSON keys | Used by |
|---|---|---|
| `argocd/github-app` | `app_id`, `installation_id`, `private_key` | `45-gitops` (repository credentials of Argo CD) |
| `argocd/argocd-secret` | `admin_password_bcrypt`, `admin_password_mtime`, `server_secretkey` | GitOps repository (External Secrets) |
| `alertmanager/telegram` | `bot_token`, `chat_id` | GitOps repository (External Secrets) |
| `apps/backend` | `jwt_key` | GitOps repository (External Secrets) |

1. Write the JSON object for a secret to a local file. Do not commit this file.
2. Set the value:

   ```sh
   aws secretsmanager put-secret-value --secret-id argocd/github-app --secret-string file://<file>
   ```

3. Do steps 1 and 2 for each secret in the table.
4. Delete the local files.

### 5. Apply `05-dns`

1. In `envs/shared/dns.tfvars`, set `zone_name` and `cloudflare_zone_id`.
2. Export the Cloudflare token:

   ```sh
   export CLOUDFLARE_API_TOKEN=<token>
   ```

3. Apply the layer:

   ```sh
   make apply LAYER=05-dns
   ```

4. Make sure that the Cloudflare zone has four `NS` records for `zone_name`.
5. Make sure that the delegation works:

   ```sh
   dig NS <zone_name>
   ```

### 6. Apply `10-network`

1. Apply the layer:

   ```sh
   make apply LAYER=10-network ENV=dev
   ```

2. Make sure that the parameter `/infra/dev/us-east-1/network/vpc_id` exists.

### 7. Apply `20-eks`

1. In `envs/dev/us-east-1/clusters/dev-shared.tfvars`, add your IAM user or role ARN to `cluster_admin_arns`.
2. If you change `kubernetes_version`, print new add-on versions and copy them to `addon_versions`:

   ```sh
   scripts/eks-addon-versions.sh <kubernetes_version>
   ```

3. Apply the layer:

   ```sh
   make apply LAYER=20-eks ENV=dev CLUSTER=dev-shared
   ```

4. Make sure that you can connect to the cluster:

   ```sh
   aws eks update-kubeconfig --name dev-shared --region us-east-1
   kubectl get nodes
   ```

5. Make sure that the parameters exist under `/infra/dev/us-east-1/eks/dev-shared/`.

### 8. Apply `30-data`

1. Apply the layer:

   ```sh
   make apply LAYER=30-data ENV=dev
   ```

2. Make sure that the RDS instance `dev-postgres` has the status `available`.
3. Make sure that the security group `dev-postgres-*` has one inbound rule for each cluster.

### 9. Apply `40-platform` and `45-gitops`

1. Apply `40-platform`:

   ```sh
   make apply LAYER=40-platform ENV=dev CLUSTER=dev-shared
   ```

2. Make sure that the secret `argocd/github-app` has a value. The plan of `45-gitops` fails without it.
3. Apply `45-gitops`:

   ```sh
   make apply LAYER=45-gitops ENV=dev CLUSTER=dev-shared
   ```

4. Make sure that the Application `root` exists and is synced:

   ```sh
   kubectl -n argocd get applications
   ```

5. Make sure that the ApplicationSets of the GitOps repository create the add-on Applications.

### 10. Apply `50-edge`

1. Wait until Argo CD deploys the backend and the ALB exists:

   ```sh
   aws elbv2 describe-load-balancers --names dev-shared-backend
   ```

2. Apply the layer:

   ```sh
   make apply LAYER=50-edge ENV=dev
   ```

3. Get the CloudFront domain:

   ```sh
   aws ssm get-parameter --name /infra/dev/us-east-1/edge/domain --query Parameter.Value --output text
   ```

4. Make sure that `https://<domain>/api/` returns a response from the backend.
5. Make sure that the frontend CI uploads the frontend. Then make sure that `https://<domain>/` returns the frontend.

## Notes

- `make apply` shows the plan and asks for approval. To approve without a prompt, add `TF_ARGS=-auto-approve`.
- To see the commands and not run them, add `DRY_RUN=1`.
- For the layer dependencies, see [Layers and the SSM contract](../layers.md).
