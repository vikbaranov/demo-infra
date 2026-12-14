locals {
  argocd_namespace = "argocd"
  github_app       = jsondecode(ephemeral.aws_secretsmanager_secret_version.github_app.secret_string)

  root_app = {
    namespace = local.argocd_namespace
    project   = "default"
    source = {
      repoURL        = var.gitops_repo_url
      targetRevision = "main"
      path           = "bootstrap"
    }
    destination = {
      server    = "https://kubernetes.default.svc"
      namespace = local.argocd_namespace
    }
    syncPolicy = {
      automated = {
        prune    = false
        selfHeal = true
      }
    }
  }
}

# Installed once: from the first sync on, the argocd Application from the GitOps repository owns the release.
resource "helm_release" "argocd" {
  name             = "argocd"
  repository       = "https://argoproj.github.io/argo-helm"
  chart            = "argo-cd"
  version          = var.argocd_chart_version
  namespace        = local.argocd_namespace
  create_namespace = true

  values = [yamlencode({
    crds = { keep = true }
    dex  = { enabled = false }
  })]

  lifecycle {
    ignore_changes = all
  }
}

resource "kubernetes_secret_v1" "gitops_repo" {
  metadata {
    name      = "gitops-repo"
    namespace = local.argocd_namespace
    labels = {
      "argocd.argoproj.io/secret-type" = "repository"
    }
  }

  data_wo = {
    type                    = "git"
    url                     = var.gitops_repo_url
    githubAppID             = local.github_app.app_id
    githubAppInstallationID = local.github_app.installation_id
    githubAppPrivateKey     = local.github_app.private_key
  }
  data_wo_revision = var.github_app_key_revision

  depends_on = [helm_release.argocd]
}

# Matched by the cluster generators of the ApplicationSets in the GitOps repository.
resource "kubernetes_secret_v1" "cluster" {
  metadata {
    name      = var.cluster_name
    namespace = local.argocd_namespace
    labels = {
      "argocd.argoproj.io/secret-type" = "cluster"
      env                              = var.env
      cluster                          = var.cluster_name
      region                           = var.region
    }
    annotations = merge(
      {
        aws_account_id               = local.account_id
        vpc_id                       = local.vpc_id
        karpenter_node_role          = data.aws_ssm_parameter.eks["karpenter_node_role_name"].insecure_value
        karpenter_interruption_queue = data.aws_ssm_parameter.eks["karpenter_interruption_queue_name"].insecure_value
      },
      { for name, arn in local.target_group_arns : "target_group_arn.${name}" => arn },
    )
  }

  data = {
    name   = var.cluster_name
    server = "https://kubernetes.default.svc"
    config = jsonencode({ tlsClientConfig = { insecure = false } })
  }

  depends_on = [helm_release.argocd]
}

resource "helm_release" "root_app" {
  name       = "argocd-root"
  repository = "https://argoproj.github.io/argo-helm"
  chart      = "argocd-apps"
  version    = "2.0.10"
  namespace  = local.argocd_namespace

  values = [yamlencode({
    applications = {
      root = local.root_app
    }
  })]

  depends_on = [
    kubernetes_secret_v1.gitops_repo,
    kubernetes_secret_v1.cluster,
  ]
}
