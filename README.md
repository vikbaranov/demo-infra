# demo-infra

Terraform code for the AWS infrastructure of the RealWorld demo.

This page is the entry point to the complete system. It gives the architecture, the setup order, the design decisions and the known gaps. The detailed guides are in [docs/README.md](docs/README.md).

## Overview

The system runs the [RealWorld](https://github.com/gothinkster/realworld) application on AWS. The backend runs in EKS. The frontend is a static site in S3 behind CloudFront. The database is RDS for PostgreSQL. Terraform creates the AWS resources. Argo CD deploys everything in the cluster from Git.

| Repository | Purpose |
|---|---|
| [demo-infra](https://github.com/vikbaranov/demo-infra) | Terraform stacks for the account, the environments and the clusters. CI for plan and apply. The stack model follows the [FAST stages](https://github.com/GoogleCloudPlatform/cloud-foundation-fabric/blob/master/fast/stages/README.md) of Google Cloud Foundation Fabric. |
| [demo-gitops](https://github.com/vikbaranov/demo-gitops) | Argo CD ApplicationSets, the cluster add-ons and the application releases. The idea, the structure and the value overlays come from the [GitOps Bridge](https://github.com/gitops-bridge-dev/gitops-bridge) pattern. |
| [demo-helm-charts](https://github.com/vikbaranov/demo-helm-charts) | The Helm chart `app` for the applications. |
| [realworld-backend-go](https://github.com/vikbaranov/realworld-backend-go) | The backend API (Go). Fork of a RealWorld implementation. |
| [angular-realworld-example-app](https://github.com/vikbaranov/angular-realworld-example-app) | The frontend (Angular). Fork of the RealWorld frontend. |

## Architecture

```mermaid
flowchart LR
  user([User])

  subgraph edgeTier[Edge]
    cf[CloudFront]
    s3[(S3: frontend)]
    alb[ALB]
  end

  subgraph vpcTier[VPC: 2 AZs]
    subgraph eksTier[EKS cluster]
      backend[backend pods]
      addons[Add-ons: Argo CD, LBC, ESO, Karpenter, KEDA, Kyverno, Prometheus, Grafana, Fluent Bit]
    end
    rds[(RDS PostgreSQL)]
  end

  subgraph awsTier[AWS services]
    ecr[(ECR)]
    sm[Secrets Manager and SSM]
    cw[CloudWatch Logs]
    kms[KMS: cosign key]
  end

  subgraph ghTier[GitHub]
    apprepos[App repositories]
    gitops[demo-gitops]
    infra[demo-infra]
  end

  user -->|HTTPS| cf
  cf -->|"*"| s3
  cf -->|"/api/*"| alb
  alb --> backend
  backend -->|TLS| rds

  apprepos -->|build, scan, sign| ecr
  apprepos -->|commit image digest| gitops
  apprepos -->|frontend files| s3
  gitops -->|Argo CD sync| eksTier
  infra -->|Terraform| vpcTier
  infra -->|Terraform| edgeTier

  eksTier -->|pull images| ecr
  addons -->|read secrets| sm
  addons -->|logs| cw
  addons -.->|verify signatures| kms
```

### Tiers

| Tier | Resources |
|---|---|
| Edge | CloudFront with two origins: the S3 bucket for the frontend, and the ALB for `/api/*`. The ALB accepts traffic only from the CloudFront origin-facing prefix list. |
| Application | The backend pods in EKS. The AWS Load Balancer Controller registers the pods in the target group of the ALB through a `TargetGroupBinding`. |
| Data | One RDS for PostgreSQL instance in isolated database subnets. The subnets have no route to the internet. |
| Platform | The cluster add-ons from `demo-gitops`: Argo CD, AWS Load Balancer Controller, External Secrets, Karpenter, KEDA, Kyverno, kube-prometheus-stack, Fluent Bit and Reloader. |

### Terraform stacks

The stacks have three scopes. A stack of a higher level reads the outputs of the lower levels from SSM parameters.

| Scope | Stacks | Contains |
|---|---|---|
| `account` | `0-bootstrap`, `1-shared` | GitHub OIDC roles, ECR repositories, the cosign KMS key, the account secrets |
| `env` | `1-network`, `2-data`, `2-edge` | VPC, RDS, ALB, CloudFront, the frontend bucket |
| `cluster` | `2-eks`, `3-platform`, `4-gitops` | EKS, Karpenter, Pod Identity roles, the Argo CD bootstrap |

For the details, see [Stack placement](docs/explanation/stack-placement.md) and [How it works](docs/explanation/how-it-works.md).

## Requirements coverage

| Requirement | Implementation |
|---|---|
| Tiered architecture | Edge, application, data and platform tiers. See [Tiers](#tiers). |
| Infrastructure as Code | Terraform for all AWS resources. Argo CD for all Kubernetes resources. Each stack has `terraform test` tests, and `make test` runs them. |
| AWS managed services | EKS, RDS, S3, CloudFront, ALB, ECR, KMS, Secrets Manager, SSM, CloudWatch Logs, SQS, EventBridge. |
| CI/CD automation | Each repository has a pull request pipeline and a release pipeline. A k6 test finds performance regressions of the backend. See [Delivery flow](#delivery-flow). |
| Containerization | The backend and the database migrations are Docker images. They run in EKS from the Helm chart `app`. The frontend is a static site. See [Design decisions](#design-decisions). |
| Backups | RDS makes a daily backup and keeps the transaction logs for 7 days. You can restore the database to any second in this period. The backups stay after the instance is deleted. |
| Centralized logging | Fluent Bit sends the container logs to CloudWatch Logs. EKS sends the control plane logs, and RDS sends the PostgreSQL logs, to CloudWatch Logs. CloudFront, the ALB and the VPC send their access and flow logs there too. Grafana reads CloudWatch Logs. |
| Observability | Prometheus keeps the metrics for 10 days. Grafana has dashboards for the application and the add-ons. Alertmanager sends alerts to Telegram. |

## Setup

Use [Bootstrap from scratch](docs/how-to/bootstrap-from-scratch.md) for the full procedure. The order is:

1. Create the state bucket and set AWS credentials in the shell.
2. Apply the `account` stacks: `account/0-bootstrap`, then `account/1-shared`.
3. Set the values of the account secrets in Secrets Manager.
4. Apply `env/1-network`.
5. Apply `env/2-data`, `env/2-edge` and `cluster/2-eks`.
6. Create the application secret.
7. Apply `cluster/3-platform` and `cluster/4-gitops`. Argo CD then deploys the add-ons and the applications.
8. Run the release pipelines of the backend and the frontend.

After step 2, CI applies all changes. A pull request shows the plan of each changed stack. A merge to `main` applies it. See [CI](docs/reference/ci.md).

Other guides:

- [Add an environment](docs/how-to/add-environment.md)
- [Add a cluster](docs/how-to/add-cluster.md)
- [Tear down an environment](docs/how-to/teardown.md)
- [Run the checks](docs/how-to/run-checks.md)

## Delivery flow

| Repository | Pull request | Merge to `main` or tag |
|---|---|---|
| `realworld-backend-go` | Lint, unit tests, API tests (Hurl against Docker Compose), image build and Trivy scan. With the label `perf`: a k6 performance test against the base branch | Build and scan the images. Push them to ECR. Sign them with cosign and the KMS key. Commit the image digests to `demo-gitops`. Wait for the rollout result from Argo CD. |
| `angular-realworld-example-app` | Lint, unit tests, end-to-end tests, build | Build. Upload the files to S3. Invalidate `index.html` in CloudFront. |
| `demo-helm-charts` | `helm lint`, `kubeconform`, `helm unittest` | A tag `v*.*.*` pushes the chart to ECR as an OCI artifact. |
| `demo-gitops` | Render all add-ons and applications, `kubeconform`, alert rule tests, diff of the rendered manifests | Argo CD syncs the change. A successful rollout in `dev` opens a promotion pull request to `prod`. |
| `demo-infra` | Format, validate, TFLint, Trivy, plan of each changed stack | Apply of each changed stack, in the order of the levels. A nightly job finds drift. |

A backend release is a Git commit in `demo-gitops`. The release file holds the image digests and the chart version. To roll back, revert the commit.

After the sync, Argo CD writes the commit status `deploy/<cluster>-<app>` on the GitOps commit. The backend release job waits for this status. The status `success` in `dev` starts the workflow `promote` in `demo-gitops`. It copies the release file of `dev` to `prod` and opens a pull request. The maintainer reviews and merges it. See [The delivery chain](https://github.com/vikbaranov/demo-gitops/blob/main/docs/explanation/how-it-works.md#the-delivery-chain).

Argo CD runs the database migrations as a `Sync` hook before the new pods start.

## Design decisions

| Decision | Reason | Trade-off |
|---|---|---|
| Stacks in three scopes, connected by SSM parameters | The reference is the [FAST stages](https://github.com/GoogleCloudPlatform/cloud-foundation-fabric/blob/master/fast/stages/README.md) of Google Cloud Foundation Fabric. Each stage is a separate root module with a number. It gives its outputs to the next stages through a predefined contract, and data flows only forward. Here, the contract is SSM parameters, not output files. As in FAST, CI uses a read-only role for plans and a read-write role for applies. Each stack has a small state and a small blast radius. A new environment or cluster is a new var file. `terraform_remote_state` would expose the full state of other stacks. | More stacks to apply. The apply order is important. |
| EKS Pod Identity, not IRSA | The trust policy of a role does not contain the OIDC provider of a cluster. A new cluster needs no change to the IAM roles. | Pod Identity needs the EKS Pod Identity agent add-on. |
| Frontend in S3 and CloudFront, not in a container | The AWS Well-Architected Framework recommends edge services for static content: [PERF04-BP06](https://docs.aws.amazon.com/wellarchitected/latest/performance-efficiency-pillar/perf_networking_choose_workload_location_network_requirements.html) "Use edge services to reduce latency and to enable content caching", and [PERF04-BP02](https://docs.aws.amazon.com/wellarchitected/latest/performance-efficiency-pillar/perf_networking_evaluate_networking_features.html). CloudFront caches the files from the S3 bucket at the edge. A static site needs no server, and the frontend does not use cluster capacity. | The frontend has its own deploy path, outside Argo CD. |
| Terraform owns the ALB | The ALB and the CloudFront origin exist before the cluster. A cluster can be replaced without a change to CloudFront. The controller only registers pods in the target group. | The ALB is not visible in Kubernetes. A new service needs a change in Terraform. |
| Argo CD bootstrap from Terraform | The idea, the structure and the value overlays come from the [GitOps Bridge](https://github.com/gitops-bridge-dev/gitops-bridge) pattern. Terraform installs and manages Argo CD. | Terraform and Argo CD both touch Argo CD. Terraform ignores the changes after the first install. |
| Karpenter with spot capacity | Nodes start only when pods need them. Empty nodes stop after one minute. Spot capacity costs less. | No on-demand fallback. Spot interruptions move pods. |
| KEDA for the backend | The backend scales on requests per second from Prometheus and on CPU. A fallback keeps 2 replicas if Prometheus is not available. | One more add-on to operate. |
| External Secrets with Secrets Manager and SSM | No secret value is in Git. RDS manages the master password. The pods get the values as Kubernetes Secrets. | The secret values for the account must be set by hand once. |
| Signed images and Kyverno | CI signs each image with a KMS key. Kyverno checks the signature, the registry, the digest and the resource requests. | The policies are in `Audit` mode. They report violations but do not block pods. |
| Recreate, not migrate | The infrastructure can be rebuilt from Git at any time. The code has no `moved` blocks or state migrations. | A change of structure can need a destroy and a new apply. |

## Security posture

| Area | Controls |
|---|---|
| Network | Private subnets for the nodes. Isolated subnets for RDS. The ALB accepts traffic only from CloudFront. The RDS security group accepts traffic only from the cluster nodes. Kubernetes network policies limit the backend traffic. |
| IAM | CI uses GitHub OIDC roles, without access keys. The plan role is read-only. Each add-on has its own Pod Identity role with the minimum permissions. IMDSv2 is required, and pods cannot get the node credentials. |
| Secrets | Secrets Manager and SSM, read by External Secrets. RDS manages the master password. CI fails if a Kubernetes Secret is in Git. |
| TLS | HTTPS from the user to CloudFront. TLS from the backend to RDS: `rds.force_ssl = 1` and `sslmode=verify-full`. |
| Supply chain | Trivy scans each image. Cosign signs each image. Deployments use image digests. Actions and charts use pinned versions. |

## Observability and operations

| Signal | Where |
|---|---|
| Metrics | Prometheus, 10 days on a gp3 volume. The backend exposes `/metrics`. |
| Dashboards | Grafana: application, Argo CD, Karpenter, KEDA and other add-ons. |
| Logs | CloudWatch Logs: `/eks/<cluster>/containers`, the EKS control plane, PostgreSQL, the [access logs](docs/reference/edge.md#access-logs) of CloudFront and the ALB, the VPC flow logs (`/aws/vpc-flow-log/<env>`). |
| Alerts | Alertmanager to Telegram. Rules for the error ratio and the p95 latency of the backend, pod restarts and add-on errors. Argo CD sends notifications for failed and degraded applications. |

To find the cause of an incident:

1. Read the alert. It gives the service and the symptom.
2. In Grafana, open the dashboard of the backend: request rate, error ratio, latency.
3. In Argo CD, find the last sync. A new release is the most frequent cause.
4. In Grafana, query the logs of the backend in CloudWatch Logs for the same time.
5. Examine the dependencies: the RDS metrics in CloudWatch, the Karpenter and KEDA dashboards for capacity.

## Known gaps

| Gap | Risk | Production fix |
|---|---|---|
| CloudFront sends API requests to the ALB over HTTP. The environment has no custom domain, so it has no ACM certificate. | The traffic between CloudFront and the ALB is not encrypted. | Add a domain and an ACM certificate. Use HTTPS to the origin. Add a secret header that the ALB checks. |
| The EKS API endpoint is public for all IP addresses. GitHub-hosted runners have no fixed IP addresses. | Only the access entries protect the API. | Use self-hosted runners in the VPC and a private endpoint. |
| The plan role can read the Secrets of the cluster. Helm keeps its releases in Secrets. | A pull request runs with this role. | Run the plans of the cluster stacks only for trusted branches, or with a separate role. |
| Kyverno policies are in `Audit` mode. | A non-compliant pod can start. | Use `Enforce` for the registry, digest and signature policies. |
| No cache tier for the API. | All API reads go to the database. | Add ElastiCache when the load needs it. |
| The backups are in the same account and region as the database. A service control policy denies AWS Backup. | A loss of the account or the region loses the backups. | Use AWS Backup with a copy to a second region or account. |
| RDS is single-AZ in `dev`. One NAT gateway in `dev`. | An AZ failure stops the database or the outbound traffic. | Set `multi_az = true` and `single_nat_gateway = false`. Both are variables. |
| The VPC flow logs contain only rejected connections. This keeps the volume and the cost low. | An investigation cannot show which accepted connections a compromised pod made. | Set `flow_log_traffic_type` to `ALL` and send the flow logs to S3. |
| The environment `prod` has no cluster. A promotion changes only the release file. | The promotion flow is not tested against a second cluster. | Create a cluster in `prod`. Argo CD then deploys the promoted release. |
| The promotion gate is only the health of the rollout in `dev`. | A release that is healthy but has errors can go to `prod`. | Add smoke tests and a soak time before the promotion pull request opens. |
| The [performance test](https://github.com/vikbaranov/realworld-backend-go/blob/main/docs/performance-tests.md) of the backend runs only when a pull request has the label `perf`. A slower route gives a warning, but does not block the merge. | A slow change can go to `main` if nobody adds the label or reads the warning. | Run the test each night on `main`. Make the test fail for a large slowdown. |
| The rulesets require a pull request and passed checks, but no approval. The project has one maintainer, and GitHub does not let authors approve their own pull requests. | One person can change `prod` without a review. | Require an approval from a code owner. |
| A service control policy denies the Pricing API. | Karpenter uses its built-in prices. | No fix is necessary for this node pool. |
| Karpenter uses only spot capacity and two instance types. | Pods stay pending when spot capacity is not available. | Allow more instance types and on-demand capacity. |

## What I would do differently

- Start with a custom domain. It removes the HTTP origin and simplifies TLS.
- Use self-hosted CI runners in the VPC from the start. Then the EKS endpoint can be private.
- Add the performance test to the backend pipeline at the start. It would show how the latency changed with each feature.
- Check the service control policies of the account first. They blocked AWS Backup, the Pricing API and the spot service-linked role.
