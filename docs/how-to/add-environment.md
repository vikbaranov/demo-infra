# Add an environment

This guide adds an environment, for example `staging`. An environment has its own VPC, databases, clusters, load balancer and CloudFront distribution. It uses the `account` stacks that exist.

## Limits in the code

- The `env` variable of the `env` and `cluster` stacks accepts only `dev`, `staging` and `prod`.
- Each `account` stack has one state for the account. The `account` stacks write their parameters under `/infra/shared/<region>/`. The `env` and `cluster` stacks read these parameters with their own region. Thus a new environment must use the region of the `account` stacks, `us-east-1`.
- The `terraform-apply` role trusts only the GitHub environments `dev` and `shared`. This limit applies only to CI. `make` uses your own credentials.

## Procedure

1. Create `envs/<env>/backend.hcl`. Copy `envs/dev/backend.hcl`. You can use the same state bucket, because the state keys start with `<env>/`.
2. Create `envs/<env>/<region>/env.tfvars` with these values:

   ```hcl
   env    = "<env>"
   region = "<region>"
   ```

3. Create a var file for each `env` stack and for `cluster/4-gitops`. Copy the files from `envs/dev/us-east-1/` and change the values.

   | File | Stack | Change |
   |---|---|---|
   | `network.tfvars` | `env/1-network` | Set `cidr` to a `/16` that does not overlap other environments. |
   | `data.tfvars` | `env/2-data` | In the map `databases`, set one entry for each database. Set `deletion_protection` and `skip_final_snapshot` for the environment. |
   | `edge.tfvars` | `env/2-edge` | Set `site_name` and `backend` (`name`, `port`, `health_check_path`). Set `force_destroy`. |
   | `gitops.tfvars` | `cluster/4-gitops` | Keep `argocd_chart_version` equal to the Argo CD version in the GitOps repository. |

4. Create the cluster file `envs/<env>/<region>/clusters/<cluster>.tfvars`. See [Add a cluster](add-cluster.md).
5. Make sure that the commands are correct before you apply:

   ```sh
   make plan STACK=env/1-network ENV=<env> DRY_RUN=1
   ```

6. Apply `env/1-network`:

   ```sh
   make apply STACK=env/1-network ENV=<env>
   ```

7. Apply `env/2-data`, `env/2-edge` and `cluster/2-eks`. These stacks have the same level, so you can apply them in parallel:

   ```sh
   make apply STACK=env/2-data ENV=<env>
   make apply STACK=env/2-edge ENV=<env>
   make apply STACK=cluster/2-eks ENV=<env> CLUSTER=<cluster>
   ```

8. Create the secret `apps/<env>/backend`. It is a JSON object with the key `jwt_key`. See [Create an application secret](create-app-secret.md):

   ```sh
   aws secretsmanager create-secret --name apps/<env>/backend --secret-string file://<file>
   ```

9. Apply `cluster/3-platform`, then `cluster/4-gitops`:

   ```sh
   make apply STACK=cluster/3-platform ENV=<env> CLUSTER=<cluster>
   make apply STACK=cluster/4-gitops ENV=<env> CLUSTER=<cluster>
   ```

10. Add the environment to the GitOps repository `demo-gitops`. Argo CD deploys the backend, and its `TargetGroupBinding` registers the pods in the target group of `env/2-edge`. No step waits for a load balancer.
11. After each stack, do the checks in the matching section of [Bootstrap from scratch](bootstrap-from-scratch.md): section 5 for `env/1-network`, section 6 for `env/2-data`, `env/2-edge` and `cluster/2-eks`, and sections 8 and 9 for `cluster/3-platform`, `cluster/4-gitops` and the application.
12. Add the environment to CI:
    1. In `.github/workflows/terraform.yml`, copy the jobs `network`, `data`, `edge`, `eks` and `cluster`, the filter `dev` and the step `clusters` of the job `changes`. Change `dev` to `<env>` in the copies. The copied jobs keep their `needs` chain. Make sure that each copy needs the copies of the earlier jobs. Add an output for the new environment and for its cluster matrix to the job `changes`. Make sure that the new `network` job needs `changes` and `account`.
    2. In GitHub, create the environment `<env>`.
    3. In `stacks/account/0-bootstrap`, add `<env>` to the trust policy of the `terraform-apply` role. Apply `account/0-bootstrap`.

The commands use the default `REGION=us-east-1`. `REGION` selects the directory `envs/<env>/<region>/` and the state key. The `region` value in `env.tfvars` sets the AWS region. Keep them equal.
