# Add an environment

This guide adds an environment, for example `staging`. An environment has its own VPC, database, clusters and CloudFront distribution. It uses the shared layers that exist.

## Limits in the code

- The `env` variable of the environment layers accepts only `dev`, `staging` and `prod`.
- The shared layers have one state, `shared/<layer>.tfstate`, and write their parameters under `/infra/shared/<region>/`. The environment layers read the shared parameters with their own region. Thus a new environment must use the region of the shared layers, `us-east-1`.
- The `terraform-apply` role trusts only the GitHub environments `dev` and `shared`. This limit applies only to CI. `make` uses your own credentials.

## Procedure

1. Create `envs/<env>/backend.hcl`. Copy `envs/dev/backend.hcl`. You can use the same state bucket, because the state keys start with `<env>/`.
2. Create `envs/<env>/<region>/env.tfvars` with these values:

   ```hcl
   env    = "<env>"
   region = "<region>"
   ```

3. Create a var file for each environment layer. Copy the files from `envs/dev/us-east-1/` and change the values.

   | File | Layer | Change |
   |---|---|---|
   | `network.tfvars` | `10-network` | Set `cidr` to a `/16` that does not overlap other environments. |
   | `data.tfvars` | `30-data` | Set `deletion_protection` and `skip_final_snapshot` for the environment. |
   | `gitops.tfvars` | `45-gitops` | Keep `argocd_chart_version` equal to the Argo CD version in the GitOps repository. |
   | `edge.tfvars` | `50-edge` | Set `api_origin_alb_name` to the ALB name of the backend in this environment. Set `force_destroy`. |

4. Create the cluster file `envs/<env>/<region>/clusters/<cluster>.tfvars`. See [Add a cluster](add-cluster.md).
5. Make sure that the commands are correct before you apply:

   ```sh
   make plan LAYER=10-network ENV=<env> DRY_RUN=1
   ```

6. Apply the layers before `50-edge` in this order:

   ```sh
   make apply LAYER=10-network ENV=<env>
   make apply LAYER=20-eks ENV=<env> CLUSTER=<cluster>
   make apply LAYER=30-data ENV=<env>
   make apply LAYER=40-platform ENV=<env> CLUSTER=<cluster>
   make apply LAYER=45-gitops ENV=<env> CLUSTER=<cluster>
   ```

7. Add the environment to the GitOps repository `demo-gitops`. Wait until the ALB of the backend exists.
8. Apply `50-edge`:

   ```sh
   make apply LAYER=50-edge ENV=<env>
   ```

9. After each layer, do the checks in [Bootstrap from scratch](bootstrap-from-scratch.md).
10. Add the environment to CI:
    1. In `.github/workflows/terraform.yml`, copy the jobs `dev`, `dev-cluster` and `dev-env`, the filter `dev` and the step `clusters` of the job `changes`. Change `dev` to `<env>` in the copies.
    2. In GitHub, create the environment `<env>`.
    3. In `stacks/00-bootstrap`, add `<env>` to the trust policy of the `terraform-apply` role. Apply `00-bootstrap`.

The commands use the default `REGION=us-east-1`. `REGION` selects the directory `envs/<env>/<region>/` and the state key. The `region` value in `env.tfvars` sets the AWS region. Keep them equal.
