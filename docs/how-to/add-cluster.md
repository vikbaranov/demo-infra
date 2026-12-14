# Add a cluster

This guide adds an EKS cluster to an environment that already exists. The new cluster uses the VPC, the databases and the load balancer of the environment. No `env` stack changes.

## Before you start

- The stacks `env/1-network`, `env/2-data` and `env/2-edge` exist.
- Your IAM identity can create EKS clusters.

## Procedure

1. Copy an existing cluster file to `envs/<env>/<region>/clusters/<name>.tfvars`. For example, copy `envs/dev/us-east-1/clusters/dev-shared.tfvars`.
2. In the new file, set `cluster_name` to `<name>`. The file name and `cluster_name` must be equal.
3. Set `cluster_admin_arns`. Include your IAM identity.
4. If you change `kubernetes_version`, print the add-on versions and copy them to `addon_versions`:

   ```sh
   scripts/eks-addon-versions.sh <kubernetes_version>
   ```

5. In the GitOps repository `demo-gitops`, add the file `envs/<env>/clusters/<name>/cluster.yaml`. For the content, see the documentation of that repository. Argo CD creates no add-on Applications for the cluster until this file exists. You can merge this change first. Argo CD ignores it until the cluster Secret exists.
6. Open a pull request with the new cluster file. Make sure that the check `dev (eks <name>)` shows the plan of `cluster/2-eks`. The check `dev (<name>)` does not plan `cluster/3-platform` and `cluster/4-gitops`, because the cluster does not exist.
7. Merge the pull request. CI applies the stacks in this order:
   1. `cluster/2-eks` of the new cluster.
   2. `cluster/3-platform` of the new cluster.
   3. `cluster/4-gitops` of the new cluster.
8. Make sure that the parameters exist under `/infra/<env>/<region>/eks/<name>/`.
9. Make sure that the Application `root` exists in the namespace `argocd` of the new cluster.
10. Make sure that the database security group `<env>-<db>-*` has an inbound rule `PostgreSQL from nodes of <name>`.
11. Make sure that the node security group of the new cluster has an inbound rule `<service> from the load balancer of <env>`.

To create the cluster from a workstation, apply the stacks with `make` in the same order:

```sh
make apply STACK=cluster/2-eks ENV=<env> CLUSTER=<name>
make apply STACK=cluster/3-platform ENV=<env> CLUSTER=<name>
make apply STACK=cluster/4-gitops ENV=<env> CLUSTER=<name>
```

## Why no `env` stack changes

`cluster/3-platform` reads the security-group ID of each database, the security-group ID of the load balancer and the port of each service from SSM. It creates these rules in the state of the new cluster:

- One inbound rule on port 5432 for each database. The rule is on the database security group. The source is the node security group of the cluster.
- One inbound rule for each service. The rule is on the node security group. The source is the security group of the load balancer.

Thus the environment stacks do not know the clusters. When you remove the cluster, Terraform removes its rules with `cluster/3-platform`.

Apply `cluster/3-platform` before `cluster/4-gitops`. Pod Identity gives credentials only to pods that start after the association exists.

## Traffic from CloudFront

CloudFront sends `/api/*` to one load balancer. The load balancer belongs to `env/2-edge`, and it has one target group for each service. The new cluster needs no change in `env/2-edge`.

The chart `app` creates a `TargetGroupBinding` in the new cluster. The AWS Load Balancer Controller of the new cluster then registers its pod IPs in the same target group. The binding uses `multiClusterTargetGroup: true`, so the pods of all clusters share the target group. The cluster Secret has the annotation `target_group_arn.<service>` that gives the ARN to the GitOps repository. To send the API traffic to one cluster only, remove the `TargetGroupBinding` of the other clusters in the GitOps repository.
