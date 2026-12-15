# Stack placement

This document describes the Terraform stacks in `stacks/`, the rules that place a resource in a stack, and the dependencies between stacks. For the SSM parameters that connect the stacks, see [SSM parameters](../reference/ssm-parameters.md).

## Scopes and levels

Each stack is a root module with its own state. The path of a stack is `stacks/<scope>/<level>-<name>`.

- The scope tells which resources the stack owns: `account`, `env` or `cluster`. The scope sets when Terraform deletes the resources.
- The level is the digit in the directory name. A stack reads only the parameters of stacks with a lower level. Stacks with the same level are independent.
- The name, without the level, appears in SSM parameter names, state keys and var-file names. Thus a change of the level changes neither the state nor the contract.

| Scope | One state for each |
|---|---|
| `account` | AWS account |
| `env` | environment and region |
| `cluster` | environment, region and cluster |

For the state key of each scope, see [Makefile](../reference/makefile.md#state-keys).

## Placement rules

Use these rules to decide where a resource belongs.

1. A resource is in the scope with which it is deleted: account, environment or cluster.
2. A stack reads only the parameters of stacks with a lower level.
3. A stack does not read the parameters of a narrower scope. `account` stacks do not read `env` and `cluster` stacks. `env` stacks do not read `cluster` stacks.
4. A stack does not use a data source for the resources of another stack. It gets the data of another stack only from SSM.
5. IAM: the stack of the principal creates the role and the trust policy. The stack that owns the resource grants the permissions.
6. A separate provider or separate credentials need a separate stack.

`make validate` runs `scripts/check-stack-reads.sh`. The script enforces rules 2, 3 and 4. It fails in each of these conditions:

- A stack reads a parameter of the same or a higher level.
- A stack reads a parameter of a narrower scope.
- A stack reads a parameter that no stack owns.
- A stack reads a parameter with a name that the check cannot resolve.
- A stack uses a data source for a resource of another stack.

## Stacks

| Stack | Level | Contains |
|---|---|---|
| `account/0-bootstrap` | 0 | GitHub OIDC provider, the CI roles with their trust policies, the base plan and apply permissions |
| `account/1-shared` | 1 | ECR repositories, the cosign KMS key, the secrets `argocd/*` and `alertmanager/*`, the `ecr-push` policy, the access of the plan role to `argocd/github-app`, the service-linked role for EC2 spot instances |
| `env/1-network` | 1 | VPC, subnets, S3 endpoint |
| `env/2-data` | 2 | One RDS instance, parameter group and security group for each entry of `databases`, the daily AWS Backup plan of the databases |
| `env/2-edge` | 2 | Load balancer, its security group, the target group and the listener, CloudFront, the frontend S3 bucket, the `frontend-deploy` policy |
| `cluster/2-eks` | 2 | EKS cluster, system node group, Karpenter and EBS CSI roles |
| `cluster/3-platform` | 3 | Pod Identity roles and associations, the security-group rules "nodes → database" and "load balancer → nodes" |
| `cluster/4-gitops` | 4 | Argo CD, the cluster Secret, the root Application |

- The security group of a database has no rules for clusters. `cluster/3-platform` adds them. See [A cluster changes no `env` stack](how-it-works.md#a-cluster-changes-no-env-stack).
- Terraform owns the load balancer, its security group, the listener and the target group. See [Terraform owns the load balancer](how-it-works.md#terraform-owns-the-load-balancer).
- There is no custom domain and no DNS stack. See [`env/2-edge` without a custom domain](how-it-works.md#env2-edge-without-a-custom-domain).

## Apply order

Apply the stacks of one level in parallel. Apply the levels in the order of their numbers.

| Level | Stacks |
|---|---|
| 0 | `account/0-bootstrap` |
| 1 | `account/1-shared`, `env/1-network` |
| 2 | `env/2-data`, `env/2-edge`, `cluster/2-eks` |
| 3 | `cluster/3-platform` |
| 4 | `cluster/4-gitops` |

- On a push to `main`, the `terraform` workflow applies the changed stacks in this order. See [CI](../reference/ci.md#jobs).
- From a workstation, apply one stack with `make apply`. See [Makefile](../reference/makefile.md).

## Dependencies

A stack depends on another stack when it reads an SSM parameter of that stack. Terraform does not see these dependencies. The levels satisfy all of them.

```mermaid
graph LR
  bootstrap[account/0-bootstrap] --> shared[account/1-shared]
  bootstrap --> eks[cluster/2-eks]
  bootstrap --> edge[env/2-edge]
  shared --> gitops[cluster/4-gitops]
  network[env/1-network] --> eks
  network --> data[env/2-data]
  network --> edge
  network --> gitops
  eks --> platform[cluster/3-platform]
  data --> platform
  edge --> platform
  eks --> gitops
  edge --> gitops
  platform -.->|apply first| gitops
```

The solid arrows are SSM reads. The dashed arrow is a dependency that no SSM read shows.

| Stack | Reads from |
|---|---|
| `account/0-bootstrap` | — |
| `account/1-shared` | `account/0-bootstrap` |
| `env/1-network` | — |
| `env/2-data` | `env/1-network` |
| `env/2-edge` | `account/0-bootstrap`, `env/1-network` |
| `cluster/2-eks` | `account/0-bootstrap`, `env/1-network` |
| `cluster/3-platform` | `cluster/2-eks`, `env/2-data`, `env/2-edge` |
| `cluster/4-gitops` | `account/1-shared`, `env/1-network`, `cluster/2-eks`, `env/2-edge` |

For the parameters that each stack reads, see [SSM parameters](../reference/ssm-parameters.md#parameters).

Dependencies that SSM does not show:

- Apply `cluster/3-platform` before `cluster/4-gitops`. `cluster/4-gitops` reads no parameter of `cluster/3-platform`, but the Pod Identity associations must exist first. See [`cluster/3-platform` before `cluster/4-gitops`](how-it-works.md#cluster3-platform-before-cluster4-gitops).
- If you add or remove a cluster, no `env` stack changes. See [A cluster changes no `env` stack](how-it-works.md#a-cluster-changes-no-env-stack).
- Destroy the stacks in the reverse order. See [The destroy order](how-it-works.md#the-destroy-order) and [Tear down an environment](../how-to/teardown.md).
