# How it works

This document explains the design of the Terraform code in this repository. For the list of stacks, the placement rules and the dependencies, see [Stack placement](stack-placement.md). For the tables of parameters, roles and settings, see the reference pages in [Documentation](../README.md#reference).

## Scope model

Each directory `stacks/<scope>/<level>-<name>` is a stack. A stack is a root module with its own state. The scope is the first part of the path. The `Makefile` takes the scope from the `STACK` value, and it has no list of stacks.

- `account` stacks hold the resources that all environments use: GitHub OIDC roles, ECR repositories, the cosign KMS key and Secrets Manager secrets.
- `env` stacks hold the resources of one environment: the VPC, the PostgreSQL instances, the load balancer, the frontend bucket and the CloudFront distribution.
- `cluster` stacks hold the resources of one EKS cluster. An environment can have more than one cluster. All clusters of an environment use the same VPC, the same databases and the same load balancer.

The placement rules put each resource in a scope. See [Placement rules](stack-placement.md#placement-rules). Thus you can add or remove a cluster and not change an `env` stack. The level in the directory name gives the apply order.

A small stack has a small blast radius. You can apply, plan or destroy one stack and not touch the others. For the scopes, the levels and the placement rules, see [Stack placement](stack-placement.md#scopes-and-levels).

## State layout

All stacks keep their state in one S3 bucket, `demo-tfstate-<account-id>`. The files `envs/shared/backend.hcl` and `envs/<env>/backend.hcl` set the bucket, the region, `use_lockfile = true` and `encrypt = true`.

The `Makefile` sets the state key from the scope. For the keys, see [Makefile](../reference/makefile.md#state-keys).

- The key has no level. Thus a change of the level does not change the state.
- `use_lockfile = true` makes Terraform lock the state with a `<key>.tflock` object in the same bucket. There is no DynamoDB table.
- The `terraform-plan` role has read-only access, but it can write and delete `*.tflock` objects. Thus a plan can take the lock.
- The `Makefile` gives each state its own Terraform data directory. Two states of the same stack do not share a `.terraform` directory.

## Var-file layering

The `Makefile` gives Terraform a list of var files. A value in a later file replaces the same value in an earlier file. For the files and their order, see [Makefile](../reference/makefile.md#var-files).

- The first file sets the values that all stacks of the scope use: `env` and `region`.
- The second file has the name of the stack. It sets the values of one stack.
- The cluster file sets the values of one cluster. `cluster/2-eks`, `cluster/3-platform` and `cluster/4-gitops` read the same cluster file.
- `cluster/3-platform` and `cluster/4-gitops` read only `cluster_name` from the cluster file. Terraform shows a warning for the other values in the file, because these stacks do not declare them.
- The `Makefile` also sets the variable `stack`. The providers write `env`, `stack` and `managed-by = "terraform"` as default tags on all AWS resources.

## SSM as the contract between stacks

A stack does not read the state of another stack. A stack writes its outputs to SSM Parameter Store, and other stacks read these parameters. For the names, the format and the list of parameters, see [SSM parameters](../reference/ssm-parameters.md).

A reader needs access only to the parameters. It does not need access to the state of the owner stack. Thus workloads in the cluster and the CI of other repositories read the same parameters as the stacks. For example, External Secrets and the frontend CI read them.

A parameter never contains a secret value. Thus read access to the parameters gives no access to a secret.

Terraform does not see the dependencies between stacks. If a parameter that a stack reads by name does not exist, the plan of the reader fails.

A stack that reads parameters by path gets no error for a missing parameter. For example, `cluster/3-platform` plans no database rules if `env/2-data` is not applied. Thus apply the stacks in the order of their levels.

The [placement rules](stack-placement.md#placement-rules) keep the reads in one direction. `make validate` runs `scripts/check-stack-reads.sh`, and the script enforces these rules.

## GitHub OIDC roles

`account/0-bootstrap` creates the GitHub Actions OIDC provider and four IAM roles. GitHub Actions workflows get AWS credentials from these roles. No workflow uses static AWS keys. For the roles, their trust policies and their permissions, see [IAM roles](../reference/iam-roles.md).

The `sub` condition of each trust policy contains the numeric IDs of the owner and of the repository. Thus a renamed or recreated repository cannot use a role.

Each stack grants the permissions on its own resources. Thus no stack needs to know the resources of another stack. See [placement rule 5](stack-placement.md#placement-rules). This rule has these results:

- `account/0-bootstrap` does not know the resources of the other stacks. It only writes the role names to SSM.
- A stack with a higher level reads the role name and adds its own policy.
- Each `env/2-edge` stack adds a policy for its own bucket and distribution to `frontend-deploy`. Thus a new environment gives these permissions with its own stack. The trust policy of `frontend-deploy` lists the GitHub environments that can assume the role. Add a new environment to `frontend_deploy_environments` too.
- When you destroy a stack, Terraform removes its permissions with it.

## `cluster/4-gitops` and the GitOps hand-off

Argo CD deploys all add-ons and applications from the GitOps repository, `demo-gitops`. Argo CD must run in the cluster before it can deploy anything. `cluster/4-gitops` does this first step. It is the only stack that connects to the Kubernetes API of the cluster. `cluster/3-platform` uses only the AWS API. Different credentials need a different stack, thus the two stacks are separate.

The `kubernetes` and `helm` providers get the endpoint and the CA certificate of the cluster from SSM. They get a token with `aws eks get-token`. Thus an apply of `cluster/4-gitops` from a workstation needs the AWS CLI and an IAM identity in `cluster_admin_arns`.

The CI roles connect to the cluster API with their access entries. See [IAM roles](../reference/iam-roles.md#eks-access-entries). The public API endpoint accepts all IP addresses, because GitHub-hosted runners have no fixed IP addresses.

`cluster/4-gitops` installs Argo CD one time. Then it creates the repository credentials, the cluster Secret and the Application `root`. After the first sync, Argo CD manages its own release from the GitOps repository. For the objects, see [Cluster Secret and Argo CD objects](../reference/cluster-secret.md).

The cluster Secret is the hand-off from Terraform to the GitOps repository. Its labels and annotations give the values of the AWS resources to the ApplicationSets. For example, the GitOps repository passes the annotation `target_group_arn.<service>` to the `TargetGroupBinding` of the application with that name.

Each cluster runs its own Argo CD, and that Argo CD manages only its own cluster.

```mermaid
graph TD
  eks[cluster/2-eks] -->|SSM: endpoint, CA, Karpenter names| gitops[cluster/4-gitops]
  network[env/1-network] -->|SSM: vpc_id| gitops
  shared[account/1-shared] -->|SSM: secret ARN| gitops
  edge[env/2-edge] -->|SSM: target group ARN| gitops
  platform[cluster/3-platform] -.->|apply first: Pod Identity| gitops
  gitops -->|Helm| argocd[Argo CD]
  gitops -->|cluster Secret: labels, annotations| argocd
  gitops -->|Application root| argocd
  argocd -->|syncs bootstrap/| repo[(demo-gitops)]
  argocd -->|add-ons, TargetGroupBinding| lbc[AWS Load Balancer Controller]
  lbc -->|registers pod IPs| tg[Target group]
  edge --> alb[Load balancer]
  edge --> tg
  edge --> cf[CloudFront]
```

## `cluster/3-platform` before `cluster/4-gitops`

`cluster/3-platform` creates one IAM role and one Pod Identity association for each add-on. The add-on itself comes from the GitOps repository. For the roles, see [IAM roles](../reference/iam-roles.md#pod-identity-roles).

`cluster/4-gitops` reads no parameter of `cluster/3-platform`. Thus the SSM reads do not show this dependency.

Pod Identity gives credentials only to pods that start after the association exists.

`cluster/4-gitops` starts Argo CD, and Argo CD starts the add-ons that need these roles. Thus the associations must exist before you apply `cluster/4-gitops`. The level of each stack gives this order.

## A cluster changes no `env` stack

The `env` stacks do not know the clusters. `cluster/3-platform` knows its cluster, and it reads the environment from SSM. Thus `cluster/3-platform` connects the cluster to the databases and to the load balancer.

`cluster/3-platform` reads the security-group ID of each database, the security-group ID of the load balancer and the port of each service. It creates these rules in the state of the cluster:

- One inbound rule `PostgreSQL from nodes of <cluster>` on port 5432 for each database. The rule is on the security group of the database. The source is the node security group of the cluster.
- One inbound rule `<service> from the load balancer of <env>` on the port of the service, for each service. The rule is on the node security group. The source is the security group of the load balancer.

The security group of a database has no rules for clusters in `env/2-data`. When you remove a cluster, Terraform removes its rules with `cluster/3-platform`.

`cluster/3-platform` reads the databases by path. Thus it creates the rule for a new database only at its next apply. See [Add a database](../how-to/add-database.md).

The traffic also needs no change in `env/2-edge`. CloudFront sends `/api/*` to one load balancer, and the load balancer has one target group for each service. The chart `app` creates a `TargetGroupBinding` in each cluster. The AWS Load Balancer Controller of that cluster then registers its pod IPs in the same target group.

The binding sets `multiClusterTargetGroup: true`, so the pods of all clusters share the target group. To send the API traffic to one cluster only, remove the `TargetGroupBinding` of the other clusters in the GitOps repository.

## `env/2-edge` without a custom domain

`env/2-edge` serves the frontend and the API on the default domain of the CloudFront distribution. It uses the CloudFront default certificate. It does not use ACM, Route 53, a DNS provider or WAF. There is no DNS stack. For the settings, see [Edge](../reference/edge.md).

This design has these results:

- An environment needs no DNS zone and no DNS token.
- The load balancer has no certificate, because there is no custom domain. Thus the API origin uses HTTP, and the traffic between CloudFront and the load balancer is not encrypted.
- The security group of the load balancer accepts traffic only from the CloudFront prefix list. Thus the load balancer accepts connections only from CloudFront.
- One distribution serves the frontend and the API on the same domain.

The distribution has no custom error responses. A custom error response applies to all paths. It would change API 404 responses to `index.html`. A CloudFront Function sends the frontend routes to `/index.html` instead.

## Terraform owns the load balancer

Terraform owns the load balancer, its security group, the listener and the target group in `env/2-edge`. The AWS Load Balancer Controller does not create them. No Ingress is in use.

The controller only registers pod IPs in the target group, with a `TargetGroupBinding`. The policy of its role has no actions that create, change or delete a load balancer. See [Limits of the `lbc` policy](../reference/iam-roles.md#limits-of-the-lbc-policy).

This design has these results:

- `env/2-edge` creates the load balancer and the target group before any cluster exists. Thus a bootstrap does not wait for a load balancer.
- The target group is empty until a pod registers.
- More than one cluster can register pods in the same target group.
- The load balancer is in the Terraform state. Thus a destroy of a cluster does not leave a load balancer in the account.

## The destroy order

Destroy the stacks in the reverse order of their levels. Some facts add steps before the destroy.

Some AWS resources are not in the Terraform state. Controllers in the cluster create them from Kubernetes objects. If these resources exist, the destroy of `cluster/2-eks` or `env/1-network` fails, or the resources stay in the account.

The Kubernetes objects that create AWS resources are Karpenter NodePools and PersistentVolumeClaims. A `TargetGroupBinding` creates no AWS resource, but it changes the targets of a target group.

- Karpenter launches EC2 instances (NodeClaims) from the NodePool `apps`. The NodePool comes from the add-on `karpenter-config` in the GitOps repository `demo-gitops`. This repository creates the Karpenter node role and the interruption queue in `stacks/cluster/2-eks/karpenter.tf`.
- The EBS CSI driver creates EBS volumes from PersistentVolumeClaims. These volumes do not stop a destroy, but they stay in the account. The StorageClass `gp3` is in the GitOps repository. This repository installs the add-on `aws-ebs-csi-driver` in `stacks/cluster/2-eks/main.tf`.
- `cluster/3-platform` creates rules that use the security group of the database and the security group of the load balancer. Thus you cannot destroy `env/2-data` and `env/2-edge` before `cluster/3-platform`. The rules are in `stacks/cluster/3-platform/network.tf`.
- The Argo CD Application `root` and the ApplicationSets use `selfHeal`, and Argo CD creates deleted objects again. They are in `stacks/cluster/4-gitops/argocd.tf` and in `bootstrap/` of the GitOps repository.
- The target groups belong to `env/2-edge` and stay after a cluster. A target of a removed cluster that remains stays unhealthy. See `stacks/env/2-edge/alb.tf`.

These facts give the order. Argo CD must stop first, because it creates deleted objects again. The `TargetGroupBinding` objects must go before the NodePools, because the AWS Load Balancer Controller needs a running node to remove their finalizer. The cluster stacks go before the `env` stacks, in the reverse order of their levels.

For the procedures, see [Remove a cluster](../how-to/remove-cluster.md) and [Tear down an environment](../how-to/teardown.md).

## CI

The workflow `.github/workflows/terraform.yml` plans the changed stacks in a pull request and applies them after a push to `main`. For the jobs, the events and the path filters, see [CI](../reference/ci.md).

- The jobs follow the levels. The job `cluster` runs after `data`, `edge` and `eks`, because `cluster/3-platform` reads the parameters of the three stacks.
- The cluster jobs come from the cluster files. Thus you do not change the workflow when you add a cluster.
- The workflow has a fixed list of environments. If you add an environment, add its jobs to the workflow. See [Add an environment](../how-to/add-environment.md).

A separate workflow removes one cluster. It does not change an `env` stack, because the rules of the cluster are in `cluster/3-platform`. See [Remove a cluster](../how-to/remove-cluster.md).
