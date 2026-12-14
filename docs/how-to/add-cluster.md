# Add a cluster

This guide adds an EKS cluster to an environment that already exists. The new cluster uses the VPC of the environment and the same database.

## Before you start

- The environment layers `10-network` and `30-data` exist.
- Your IAM identity can create EKS clusters.

## Procedure

1. Copy an existing cluster file to `envs/<env>/<region>/clusters/<name>.tfvars`. For example, copy `envs/dev/us-east-1/clusters/dev-shared.tfvars`.
2. In the new file, set `cluster_name` to `<name>`. The file name and `cluster_name` must be equal.
3. Set `cluster_admin_arns`. Include your IAM identity.
4. If you change `kubernetes_version`, print the add-on versions and copy them to `addon_versions`:

   ```sh
   scripts/eks-addon-versions.sh <kubernetes_version>
   ```

5. Apply `20-eks`:

   ```sh
   make apply LAYER=20-eks ENV=<env> CLUSTER=<name>
   ```

6. Make sure that the parameters exist under `/infra/<env>/<region>/eks/<name>/`.
7. Apply `40-platform` and `45-gitops`:

   ```sh
   make apply LAYER=40-platform ENV=<env> CLUSTER=<name>
   make apply LAYER=45-gitops ENV=<env> CLUSTER=<name>
   ```

8. Make sure that the Application `root` exists in the namespace `argocd` of the new cluster.
9. In the GitOps repository `demo-gitops`, add the file `envs/<env>/clusters/<name>/cluster.yaml`. For the content, see the documentation of that repository. Argo CD creates no add-on Applications for the cluster until this file exists.
10. Apply `30-data` again:

    ```sh
    make apply LAYER=30-data ENV=<env>
    ```

11. Make sure that the database security group `<env>-postgres-*` has an inbound rule `PostgreSQL from nodes of <name>`.
12. In `.github/workflows/terraform.yml`, copy the steps `eks`, `platform` and `gitops` of the job `<env>`. Change the cluster name in `key` and in the var files. Otherwise CI does not plan or apply the cluster layers of the new cluster.

## Why `30-data` must be applied again

`30-data` reads the `node_security_group_id` parameter of all clusters under `/infra/<env>/<region>/eks/`. It creates one inbound rule on port 5432 for each cluster. Terraform does not see this dependency. If you do not apply `30-data`, the pods of the new cluster cannot connect to the database.

## Traffic from CloudFront

`50-edge` sends `/api/*` to one ALB, set by `api_origin_alb_name` in `envs/<env>/<region>/edge.tfvars`. To send the API traffic to the new cluster, do these steps:

1. Make sure that the ALB of the new cluster exists.
2. Set `api_origin_alb_name` to the name of that ALB.
3. Apply `50-edge`:

   ```sh
   make apply LAYER=50-edge ENV=<env>
   ```
