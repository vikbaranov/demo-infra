# Remove a cluster

This guide removes one EKS cluster from an environment. The `env` stacks do not change. For the reasons for the order of the steps, see [The destroy order](../explanation/how-it-works.md#the-destroy-order).

## Before you start

- Set `AWS_PROFILE=<profile>` for an identity with admin access.
- Make sure that your IAM identity is in `cluster_admin_arns` of the cluster file.
- If the region is not `us-east-1`, add `REGION=<region>` to each `make` command and `--region <region>` to each `aws` command.
- Connect `kubectl` to the cluster:

  ```sh
  aws eks update-kubeconfig --name <cluster> --region <region>
  ```

## Procedure

### 1. Stop Argo CD

1. Delete the Application `root`. It has no finalizer, so Kubernetes deletes only the Application:

   ```sh
   kubectl -n argocd delete application root
   ```

2. Delete the ApplicationSets:

   ```sh
   kubectl -n argocd delete applicationsets --all
   ```

3. Make sure that no Applications remain:

   ```sh
   kubectl -n argocd get applications
   ```

The ApplicationSets use `preserveResourcesOnDeletion: true`. The add-ons continue to run. Argo CD does not create the deleted objects again.

### 2. Delete the Kubernetes objects that create AWS resources

Do steps 1 to 3 before step 4. For the reason, see [The destroy order](../explanation/how-it-works.md#the-destroy-order).

1. Delete all `TargetGroupBinding` objects. The controller deregisters the pod IPs of this cluster:

   ```sh
   kubectl delete targetgroupbindings --all -A
   ```

2. Get the ARN of each target group `<env>-*`:

   ```sh
   aws ssm get-parameters-by-path --recursive --path /infra/<env>/<region>/edge/backends/ --region <region> --query "Parameters[?ends_with(Name, '/target_group_arn')].Value"
   ```

3. Make sure that the target group has no targets of this cluster. Do this step for each target group:

   ```sh
   aws elbv2 describe-target-health --target-group-arn <target-group-arn> --region <region>
   ```

   The target groups stay in `env/2-edge`. If a target of this cluster remains, the target stays unhealthy.

4. Delete all Karpenter NodePools:

   ```sh
   kubectl delete nodepools --all
   ```

5. Wait until no NodeClaims remain:

   ```sh
   kubectl get nodeclaims
   ```

### 3. Destroy the cluster stacks

Use the decommission workflow or `make`. Today the workflow accepts only the environment `dev`. For the steps of the workflow, see [CI](../reference/ci.md#decommission-workflow).

To use the workflow:

1. In GitHub, start the workflow `terraform-decommission` by hand.
2. Set the inputs `env` and `cluster`. If the region is not `us-east-1`, set `region`.
3. Type the cluster name again in the input `confirm`.
4. Make sure that the workflow run is successful.

To use `make`:

1. Make sure that the secret `argocd/github-app` has a value. The destroy of `cluster/4-gitops` reads it.
2. Destroy the stacks in this order:

   ```sh
   make destroy STACK=cluster/4-gitops ENV=<env> CLUSTER=<cluster>
   make destroy STACK=cluster/3-platform ENV=<env> CLUSTER=<cluster>
   make destroy STACK=cluster/2-eks ENV=<env> CLUSTER=<cluster>
   ```

### 4. Delete the cluster file

Do this section only after section 3. The `make` commands and the workflow need the cluster file.

1. Delete the file `envs/<env>/<region>/clusters/<cluster>.tfvars`.
2. Open a pull request with this change.
3. Make sure that the pull request has no checks for the removed cluster.
4. Merge the pull request.

While the cluster file exists, CI has jobs for the cluster. An apply of these jobs creates the cluster again.

## Checks

1. Make sure that the cluster does not exist. The command must return `ResourceNotFoundException`:

   ```sh
   aws eks describe-cluster --name <cluster> --region <region>
   ```

2. Make sure that no parameters remain under `/infra/<env>/<region>/eks/<cluster>/`:

   ```sh
   aws ssm get-parameters-by-path --path /infra/<env>/<region>/eks/<cluster>/ --region <region>
   ```

3. Make sure that the database security group `<env>-<db>-*` has no inbound rule `PostgreSQL from nodes of <cluster>`.
4. Make sure that the other clusters of the environment still have healthy targets in the target groups.

## After the removal

- The KMS key of the cluster stays in the state `PendingDeletion` for 30 days.
- EBS volumes that the EBS CSI driver created stay in the state `available`. Delete them by hand.
- CloudWatch log groups that Fluent Bit created under `/eks/<cluster>/` are not in the Terraform state. Delete them by hand.
