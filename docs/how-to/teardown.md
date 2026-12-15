# Tear down an environment

This guide destroys an environment and, as an option, the `account` stacks. Remove the clusters first. Then destroy `env/2-edge` and `env/2-data`. Then destroy `env/1-network`. For the reasons for this order, see [The destroy order](../explanation/how-it-works.md#the-destroy-order).

## Before you start

- Set `AWS_PROFILE=<profile>` for an identity with admin access.
- Make sure that your IAM identity is in `cluster_admin_arns` of each cluster file.
- If the region is not `us-east-1`, add `REGION=<region>` to each `make` command and `--region <region>` to each `aws` command.

## Procedure

### 1. Remove the clusters

Do this section for each cluster of the environment.

1. Connect `kubectl` to the cluster:

   ```sh
   aws eks update-kubeconfig --name <cluster> --region <region>
   ```

2. Do section 1, "Stop Argo CD", of [Remove a cluster](remove-cluster.md#1-stop-argo-cd).
3. Do section 2, "Delete the Kubernetes objects that create AWS resources", of [Remove a cluster](remove-cluster.md#2-delete-the-kubernetes-objects-that-create-aws-resources).
4. Do section 3, "Destroy the cluster stacks", of [Remove a cluster](remove-cluster.md#3-destroy-the-cluster-stacks).
5. Make sure that the cluster does not exist. The command must return `ResourceNotFoundException`:

   ```sh
   aws eks describe-cluster --name <cluster> --region <region>
   ```

### 2. Destroy `env/2-edge`

1. If `force_destroy = false` in `edge.tfvars`, delete all object versions from the frontend bucket.
2. Destroy the stack:

   ```sh
   make destroy STACK=env/2-edge ENV=<env>
   ```

### 3. Destroy `env/2-data`

1. If `deletion_protection = true` for a database in `data.tfvars`, set it to `false`. Then apply `env/2-data`.
2. If `skip_final_snapshot = false`, RDS creates a final snapshot. Delete it after the destroy if you do not need it.
3. Destroy the stack:

   ```sh
   make destroy STACK=env/2-data ENV=<env>
   ```

4. The automated backups stay until their retention period ends. To delete them earlier, use `aws rds delete-db-instance-automated-backup`.

You can do section 2 and section 3 in any order. The stacks do not depend on each other.

### 4. Destroy `env/1-network`

1. Destroy the stack:

   ```sh
   make destroy STACK=env/1-network ENV=<env>
   ```

2. If the destroy fails on a subnet or the VPC, find the network interfaces that remain in the VPC. Delete their owners. Then destroy again.

### 5. Destroy the `account` stacks (optional)

Do this section only if no environment remains.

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

- The secrets of `account/1-shared` stay recoverable for 7 days. During this time, you cannot create a secret with the same name.
- The application secrets `apps/<env>/*` are not in the Terraform state. Delete them by hand. See [Create an application secret](create-app-secret.md#delete-a-secret).
- The cosign KMS key stays in the state `PendingDeletion` for 30 days.
- For the resources that stay after each cluster, see [After the removal](remove-cluster.md#after-the-removal).
