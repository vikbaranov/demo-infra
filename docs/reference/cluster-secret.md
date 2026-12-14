# Cluster Secret and Argo CD objects

This page lists the Kubernetes objects that `cluster/4-gitops` creates, and the labels and annotations of the cluster Secret. All objects are in the namespace `argocd`. For the design, see [`cluster/4-gitops` and the GitOps hand-off](../explanation/how-it-works.md#cluster4-gitops-and-the-gitops-hand-off).

## Objects

| Object | Purpose |
|---|---|
| Helm release `argocd` (chart `argo-cd`) | Installs Argo CD one time. `ignore_changes = all` is set. After the first sync, the Argo CD Application from the GitOps repository manages the release. |
| Secret `gitops-repo` | Repository credentials for `gitops_repo_url`. The GitHub App values come from the Secrets Manager secret `argocd/github-app`. |
| Secret `<cluster>` with the label `argocd.argoproj.io/secret-type: cluster` | Registers the cluster in Argo CD. The ApplicationSets in the GitOps repository select this Secret. |
| Helm release `argocd-root` (chart `argocd-apps`) | Creates the Application `root`. It syncs the path `bootstrap` from the `main` branch of the GitOps repository, with `selfHeal = true` and `prune = false`. |

## Secret `gitops-repo`

- The Secret uses write-only data. Terraform does not keep the private key in the state.
- To send a rotated key to the cluster, increase `github_app_key_revision`. Then apply `cluster/4-gitops`.

## Cluster Secret

The name of the cluster Secret is the cluster name.

| Kind | Key | Value |
|---|---|---|
| Label | `argocd.argoproj.io/secret-type` | `cluster` |
| Label | `env` | `var.env` |
| Label | `cluster` | `var.cluster_name` |
| Label | `region` | `var.region` |
| Annotation | `aws_account_id` | AWS account ID of the caller |
| Annotation | `vpc_id` | Parameter `network/vpc_id` |
| Annotation | `karpenter_node_role` | Parameter `eks/<cluster>/karpenter_node_role_name` |
| Annotation | `karpenter_interruption_queue` | Parameter `eks/<cluster>/karpenter_interruption_queue_name` |
| Annotation | `target_group_arn.<service>` | Parameter `edge/backends/<service>/target_group_arn`, one annotation for each service |

The parameters are under `/infra/<env>/<region>/`. See [SSM parameters](ssm-parameters.md#parameters).

| Data key | Value |
|---|---|
| `name` | `var.cluster_name` |
| `server` | `https://kubernetes.default.svc` |
| `config` | JSON with `tlsClientConfig.insecure = false` |
