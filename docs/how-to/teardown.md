# Tear down an environment

This guide destroys an environment and, as an option, the `account` stacks. Destroy the cluster stacks first. Then destroy `env/2-edge` and `env/2-data`. Then destroy `env/1-network`.

## Facts that set the order

Some AWS resources are not in the Terraform state. Controllers in the cluster create them from Kubernetes objects. If these resources exist, the destroy of `cluster/2-eks` or `env/1-network` fails, or the resources stay in the account.

The Kubernetes objects that create AWS resources are Karpenter NodePools and PersistentVolumeClaims. A `TargetGroupBinding` changes the targets of a target group. No Ingress creates a load balancer. Terraform owns the load balancer and the target group in `env/2-edge`.

| Fact | Where it is defined |
|---|---|
| Karpenter launches EC2 instances (NodeClaims) from the NodePool `apps`. | GitOps repository `demo-gitops`: add-on `karpenter-config`. This repository: Karpenter node role and interruption queue in `stacks/cluster/2-eks/karpenter.tf`. |
| The EBS CSI driver creates EBS volumes from PersistentVolumeClaims. These volumes do not stop a destroy, but they stay in the account. | GitOps repository `demo-gitops`: StorageClass `gp3`. This repository: add-on `aws-ebs-csi-driver` in `stacks/cluster/2-eks/main.tf`. |
| `cluster/3-platform` creates the rules "nodes → database" and "load balancer → nodes". The first rule is on the security group of the database. The second rule is on the node security group. The rules use the security group of the database and the security group of the load balancer. Thus you cannot destroy `env/2-data` and `env/2-edge` before `cluster/3-platform`. | `stacks/cluster/3-platform/network.tf` |
| The Argo CD Application `root` and the ApplicationSets use `selfHeal`. Argo CD creates deleted objects again. | `stacks/cluster/4-gitops/argocd.tf`, GitOps repository `demo-gitops`: `bootstrap/` |

Thus stop Argo CD first. Then delete the Kubernetes objects and the `TargetGroupBinding` objects. Do these two steps for each cluster of the environment. Then destroy the cluster stacks in the reverse order of their levels. Then destroy the `env` stacks.

## Before you start

- Set `AWS_PROFILE=<profile>` for an identity with admin access.
- Make sure that your IAM identity is in `cluster_admin_arns`.
- Connect `kubectl` to the cluster:

  ```sh
  aws eks update-kubeconfig --name <cluster> --region <region>
  ```

## Procedure

### 1. Stop Argo CD

Do this section for each cluster of the environment.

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

Do this section for each cluster of the environment.

1. Delete all Karpenter NodePools:

   ```sh
   kubectl delete nodepools --all
   ```

2. Wait until no NodeClaims remain:

   ```sh
   kubectl get nodeclaims
   ```

3. Delete all `TargetGroupBinding` objects. The controller deregisters the pod IPs of this cluster:

   ```sh
   kubectl delete targetgroupbindings --all -A
   ```

4. Make sure that the target groups have no targets of this cluster. Do this for each target group `<env>-*`:

   ```sh
   aws elbv2 describe-target-health --target-group-arn <target-group-arn>
   ```

   The target groups stay in `env/2-edge`. If a target of this cluster remains, the target stays unhealthy.

### 3. Destroy the cluster stacks

Do this section for each cluster of the environment.

1. Make sure that the secret `argocd/github-app` has a value. The destroy of `cluster/4-gitops` reads it.
2. Destroy the stacks in this order:

   ```sh
   make destroy STACK=cluster/4-gitops ENV=<env> CLUSTER=<cluster>
   make destroy STACK=cluster/3-platform ENV=<env> CLUSTER=<cluster>
   make destroy STACK=cluster/2-eks ENV=<env> CLUSTER=<cluster>
   ```

3. The KMS key of the cluster stays in the state `PendingDeletion` for 30 days.

### 4. Destroy `env/2-edge`

1. If `force_destroy = false` in `edge.tfvars`, delete all object versions from the frontend bucket.
2. Destroy the stack:

   ```sh
   make destroy STACK=env/2-edge ENV=<env>
   ```

### 5. Destroy `env/2-data`

1. If `deletion_protection = true` for a database in `data.tfvars`, set it to `false`. Then apply `env/2-data`.
2. If `skip_final_snapshot = false`, RDS creates a final snapshot. Delete it after the destroy if you do not need it.
3. Destroy the stack:

   ```sh
   make destroy STACK=env/2-data ENV=<env>
   ```

You can do section 4 and section 5 in any order. The stacks do not depend on each other.

### 6. Destroy `env/1-network`

1. Destroy the stack:

   ```sh
   make destroy STACK=env/1-network ENV=<env>
   ```

2. If the destroy fails on a subnet or the VPC, find the network interfaces that remain in the VPC. Delete their owners. Then destroy again.

### 7. Destroy the `account` stacks (optional)

Do this step only if no environment remains.

1. Delete all images from the ECR repositories `backend`, `migrations` and `charts/app`. The repositories use `force_delete = false`.
2. Destroy `account/1-shared`:

   ```sh
   make destroy STACK=account/1-shared
   ```

3. Destroy `account/0-bootstrap`:

   ```sh
   make destroy STACK=account/0-bootstrap
   ```

4. If you do not need the state, delete the bucket `demo-tfstate-<account-id>` by hand.

## After the teardown

- The secrets of `account/1-shared` and the secrets `apps/<env>/*` of `env/2-data` stay recoverable for 7 days. During this time, you cannot create a secret with the same name.
- The cosign KMS key stays in the state `PendingDeletion` for 30 days.
- EBS volumes that the EBS CSI driver created stay in the state `available`. Delete them by hand.
- CloudWatch log groups that Fluent Bit created under `/eks/<cluster>/` are not in the Terraform state. Delete them by hand.
