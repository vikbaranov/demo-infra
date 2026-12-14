# Add a cluster

This guide adds an EKS cluster to an environment that already exists. The new cluster uses the VPC, the databases and the load balancer of the environment. No `env` stack changes. For the reason, see [A cluster changes no `env` stack](../explanation/how-it-works.md#a-cluster-changes-no-env-stack).

## Before you start

- The stacks `env/1-network`, `env/2-data` and `env/2-edge` exist.
- Your IAM identity can create EKS clusters.
- Today CI has jobs only for `dev`. For another environment, apply the stacks from a workstation.
- If the region is not `us-east-1`, add `REGION=<region>` to each `make` command and `--region <region>` to each `aws` command.

## Procedure

1. Copy an existing cluster file to `envs/<env>/<region>/clusters/<name>.tfvars`. For example, copy `envs/dev/us-east-1/clusters/dev-shared.tfvars`.
2. In the new file, set `cluster_name` to `<name>`. The file name and `cluster_name` must be equal.
3. Set `cluster_admin_arns`. Include your IAM identity.
4. If you change `kubernetes_version`, print the add-on versions and copy them to `addon_versions`:

   ```sh
   scripts/eks-addon-versions.sh <kubernetes_version>
   ```

5. In the GitOps repository `demo-gitops`, add the file `envs/<env>/clusters/<name>/cluster.yaml`. For the content, see the documentation of that repository. Argo CD creates no add-on Applications for the cluster until this file exists. You can merge this change first. Argo CD ignores it until the cluster Secret exists.
6. Open a pull request with the new cluster file.
7. Make sure that the check `<env> (eks <name>)` shows the plan of `cluster/2-eks`. The check `<env> (<name>)` does not plan `cluster/3-platform` and `cluster/4-gitops`, because the cluster does not exist.
8. Merge the pull request. CI applies the stacks in this order:
   1. `cluster/2-eks` of the new cluster.
   2. `cluster/3-platform` of the new cluster.
   3. `cluster/4-gitops` of the new cluster.
9. Make sure that the parameters exist under `/infra/<env>/<region>/eks/<name>/`.
10. Make sure that the Application `root` exists in the namespace `argocd` of the new cluster.
11. Make sure that the database security group `<env>-<db>-*` has an inbound rule `PostgreSQL from nodes of <name>`.
12. Make sure that the node security group of the new cluster has an inbound rule `<service> from the load balancer of <env>`.

To create the cluster from a workstation, apply the stacks with `make` in the same order. Apply `cluster/3-platform` before `cluster/4-gitops`, because the [Pod Identity associations must exist first](../explanation/how-it-works.md#cluster3-platform-before-cluster4-gitops):

```sh
make apply STACK=cluster/2-eks ENV=<env> CLUSTER=<name>
make apply STACK=cluster/3-platform ENV=<env> CLUSTER=<name>
make apply STACK=cluster/4-gitops ENV=<env> CLUSTER=<name>
```
