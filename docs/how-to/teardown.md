# Tear down an environment

This guide destroys an environment and, as an option, the shared layers. Destroy the layers in the reverse order of their numbers.

## Facts that set the order

Some AWS resources are not in the Terraform state. Controllers in the cluster create them from Kubernetes objects. If these resources exist, the destroy of `20-eks` or `10-network` fails, or the resources stay in the account.

| Fact | Where it is defined |
|---|---|
| The AWS Load Balancer Controller creates the backend ALB and its security groups from the backend Ingress. | GitOps repository `demo-gitops`: Ingress of the `backend` app. This repository: `api_origin_alb_name` in `edge.tfvars`, `kubernetes.io/role/elb` subnet tags in `stacks/10-network/main.tf`. |
| Karpenter launches EC2 instances (NodeClaims) from the NodePool `apps`. | GitOps repository `demo-gitops`: add-on `karpenter-config`. This repository: Karpenter node role and interruption queue in `stacks/20-eks/karpenter.tf`. |
| The EBS CSI driver creates EBS volumes from PersistentVolumeClaims. These volumes do not stop a destroy, but they stay in the account. | GitOps repository `demo-gitops`: StorageClass `gp3`. This repository: add-on `aws-ebs-csi-driver` in `stacks/20-eks/main.tf`. |
| `50-edge` reads the ALB with the data source `aws_lb`. If the ALB does not exist, the destroy of `50-edge` fails. | `stacks/50-edge/data.tf` |
| The Pod Identity role of the AWS Load Balancer Controller is in `40-platform`. Without this role, the controller cannot delete the ALB. | `stacks/40-platform/pod_identity.tf` |
| The Argo CD Application `root` and the ApplicationSets use `selfHeal`. Argo CD creates deleted objects again. | `stacks/45-gitops/argocd.tf`, GitOps repository `demo-gitops`: `bootstrap/` |

Thus destroy `50-edge` first. Then delete the Kubernetes objects. Then destroy `45-gitops` and `40-platform`.

## Before you start

- Set `AWS_PROFILE=<profile>` for an identity with admin access.
- Make sure that your IAM identity is in `cluster_admin_arns`.
- Connect `kubectl` to the cluster:

  ```sh
  aws eks update-kubeconfig --name <cluster> --region <region>
  ```

## Procedure

### 1. Destroy `50-edge`

1. If `force_destroy = false` in `edge.tfvars`, delete all object versions from the frontend bucket.
2. Destroy the layer:

   ```sh
   make destroy LAYER=50-edge ENV=<env>
   ```

### 2. Stop Argo CD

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

### 3. Delete the Kubernetes objects that create AWS resources

1. Delete all Ingress objects:

   ```sh
   kubectl delete ingress --all --all-namespaces
   ```

2. Wait until the ALB does not exist. This command must return `LoadBalancerNotFound`:

   ```sh
   aws elbv2 describe-load-balancers --names <api_origin_alb_name>
   ```

3. Delete all Karpenter NodePools:

   ```sh
   kubectl delete nodepools --all
   ```

4. Wait until no NodeClaims remain:

   ```sh
   kubectl get nodeclaims
   ```

### 4. Destroy `45-gitops` and `40-platform`

1. Make sure that the secret `argocd/github-app` has a value. The destroy of `45-gitops` reads it.
2. Destroy the layers:

   ```sh
   make destroy LAYER=45-gitops ENV=<env> CLUSTER=<cluster>
   make destroy LAYER=40-platform ENV=<env> CLUSTER=<cluster>
   ```

3. If the environment has more than one cluster, do sections 2, 3 and 4 for each cluster.

### 5. Destroy `30-data`

1. If `deletion_protection = true` in `data.tfvars`, set it to `false`. Then apply `30-data`.
2. If `skip_final_snapshot = false`, RDS creates a final snapshot. Delete it after the destroy if you do not need it.
3. Destroy the layer:

   ```sh
   make destroy LAYER=30-data ENV=<env>
   ```

### 6. Destroy `20-eks`

1. Destroy the layer for each cluster:

   ```sh
   make destroy LAYER=20-eks ENV=<env> CLUSTER=<cluster>
   ```

2. The KMS key of the cluster stays in the state `PendingDeletion` for 30 days.

### 7. Destroy `10-network`

1. Destroy the layer:

   ```sh
   make destroy LAYER=10-network ENV=<env>
   ```

2. If the destroy fails on a subnet or the VPC, find the network interfaces that remain in the VPC. Delete their owners. Then destroy again.

### 8. Destroy the shared layers (optional)

Do this step only if no environment remains.

1. If the Route 53 zone has records that Terraform does not manage, delete them. External DNS in the cluster can create such records.
2. Destroy `05-dns` with `CLOUDFLARE_API_TOKEN` set:

   ```sh
   make destroy LAYER=05-dns
   ```

3. Delete all images from the ECR repositories `backend`, `migrations` and `charts/app`. The repositories use `force_delete = false`.
4. Destroy `01-shared`:

   ```sh
   make destroy LAYER=01-shared
   ```

5. Destroy `00-bootstrap`:

   ```sh
   make destroy LAYER=00-bootstrap
   ```

6. If you do not need the state, delete the bucket `demo-tfstate-<account-id>` by hand.

## After the teardown

- The secrets of `01-shared` stay recoverable for 7 days. During this time, you cannot create a secret with the same name.
- The cosign KMS key stays in the state `PendingDeletion` for 30 days.
- EBS volumes that the EBS CSI driver created stay in the state `available`. Delete them by hand.
- CloudWatch log groups that Fluent Bit created under `/eks/<cluster>/` are not in the Terraform state. Delete them by hand.
