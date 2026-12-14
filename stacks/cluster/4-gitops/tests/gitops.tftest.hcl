mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "123456789012"
      arn        = "arn:aws:iam::123456789012:user/terraform"
      user_id    = "AROAEXAMPLE:session"
    }
  }

  mock_ephemeral "aws_secretsmanager_secret_version" {
    defaults = {
      secret_string = "{\"app_id\":\"1\",\"installation_id\":\"2\",\"private_key\":\"test-key\"}"
    }
  }
}

mock_provider "kubernetes" {}
mock_provider "helm" {}

override_data {
  target = data.aws_ssm_parameter.eks["cluster_name"]
  values = {
    insecure_value = "dev-shared"
  }
}

override_data {
  target = data.aws_ssm_parameter.eks["cluster_endpoint"]
  values = {
    insecure_value = "https://ABCDEF.gr7.us-east-1.eks.amazonaws.com"
  }
}

override_data {
  target = data.aws_ssm_parameter.eks["cluster_certificate_authority_data"]
  values = {
    insecure_value = "Y2VydA=="
  }
}

override_data {
  target = data.aws_ssm_parameter.eks["karpenter_node_role_name"]
  values = {
    insecure_value = "Karpenter-dev-shared-node"
  }
}

override_data {
  target = data.aws_ssm_parameter.eks["karpenter_interruption_queue_name"]
  values = {
    insecure_value = "Karpenter-dev-shared"
  }
}

override_data {
  target = data.aws_ssm_parameter.vpc_id
  values = {
    insecure_value = "vpc-0123456789abcdef0"
  }
}

override_data {
  target = data.aws_ssm_parameter.github_app_secret_arn
  values = {
    insecure_value = "arn:aws:secretsmanager:us-east-1:123456789012:secret:argocd/github-app-AbCdEf"
  }
}

override_data {
  target = data.aws_ssm_parameters_by_path.edge_backends
  values = {
    names = [
      "/infra/dev/us-east-1/edge/backends/backend/port",
      "/infra/dev/us-east-1/edge/backends/backend/target_group_arn",
    ]
    values = [
      "8080",
      "arn:aws:elasticloadbalancing:us-east-1:123456789012:targetgroup/dev-backend/0123456789abcdef",
    ]
  }
}

variables {
  env                  = "dev"
  region               = "us-east-1"
  stack                = "cluster/4-gitops"
  cluster_name         = "dev-shared"
  argocd_chart_version = "10.20.9"
  gitops_repo_url      = "https://github.com/example/gitops.git"
}

run "cluster_secret" {
  command = plan

  assert {
    condition     = kubernetes_secret_v1.cluster.metadata[0].name == "dev-shared" && kubernetes_secret_v1.cluster.metadata[0].namespace == "argocd"
    error_message = "The cluster secret must be named after the cluster and live in argocd."
  }

  assert {
    condition = kubernetes_secret_v1.cluster.metadata[0].labels == tomap({
      "argocd.argoproj.io/secret-type" = "cluster"
      env                              = "dev"
      cluster                          = "dev-shared"
      region                           = "us-east-1"
    })
    error_message = "The cluster secret must carry exactly the secret-type, env, cluster and region labels."
  }

  assert {
    condition = kubernetes_secret_v1.cluster.metadata[0].annotations == tomap({
      aws_account_id               = "123456789012"
      vpc_id                       = "vpc-0123456789abcdef0"
      karpenter_node_role          = "Karpenter-dev-shared-node"
      karpenter_interruption_queue = "Karpenter-dev-shared"
      "target_group_arn.backend"   = "arn:aws:elasticloadbalancing:us-east-1:123456789012:targetgroup/dev-backend/0123456789abcdef"
    })
    error_message = "The cluster secret annotations must come from the caller identity and the SSM parameters, with one target group ARN for each backend."
  }

  assert {
    condition     = nonsensitive(kubernetes_secret_v1.cluster.data["name"]) == "dev-shared" && nonsensitive(kubernetes_secret_v1.cluster.data["server"]) == "https://kubernetes.default.svc"
    error_message = "The cluster secret must register the local API server under the cluster name."
  }
}

run "argocd_release" {
  command = plan

  assert {
    condition     = helm_release.argocd.name == "argocd" && helm_release.argocd.namespace == "argocd" && helm_release.argocd.chart == "argo-cd"
    error_message = "ArgoCD must be the argo-cd chart released as argocd in namespace argocd."
  }

  assert {
    condition     = helm_release.argocd.version == "10.20.9"
    error_message = "The ArgoCD chart version must come from argocd_chart_version."
  }

  assert {
    condition     = !can(yamldecode(helm_release.argocd.values[0]).configs.secret.createSecret)
    error_message = "The bootstrap release must let the chart create argocd-secret."
  }
}

# data is computed, so it is only known after a (mocked) apply.
run "repo_secret_write_only" {
  command = apply

  assert {
    condition     = kubernetes_secret_v1.gitops_repo.data == null || length(nonsensitive(kubernetes_secret_v1.gitops_repo.data)) == 0
    error_message = "Repository credentials must only be passed through data_wo."
  }

  assert {
    condition     = kubernetes_secret_v1.gitops_repo.data_wo_revision == 1
    error_message = "data_wo_revision must come from github_app_key_revision."
  }

  assert {
    condition     = kubernetes_secret_v1.gitops_repo.metadata[0].namespace == "argocd" && kubernetes_secret_v1.gitops_repo.metadata[0].labels["argocd.argoproj.io/secret-type"] == "repository"
    error_message = "The repository secret must be an ArgoCD repository secret in argocd."
  }
}

run "root_app" {
  command = plan

  assert {
    condition     = local.root_app.source.path == "bootstrap" && local.root_app.source.repoURL == "https://github.com/example/gitops.git"
    error_message = "The root app must point at bootstrap/ of the GitOps repository."
  }

  assert {
    condition     = local.root_app.syncPolicy.automated.prune == false
    error_message = "The root app must not prune."
  }

  assert {
    condition     = yamldecode(helm_release.root_app.values[0]).applications.root == local.root_app && helm_release.root_app.chart == "argocd-apps"
    error_message = "The root app must be rendered by the argocd-apps chart."
  }
}

run "github_app_key_revision_bump" {
  command = plan

  variables {
    github_app_key_revision = 2
  }

  assert {
    condition     = kubernetes_secret_v1.gitops_repo.data_wo_revision == 2
    error_message = "data_wo_revision must follow github_app_key_revision."
  }
}

run "todo_argocd_chart_version_rejected" {
  command = plan

  variables {
    argocd_chart_version = "TODO_ARGOCD_CHART_VERSION"
  }

  expect_failures = [var.argocd_chart_version]
}
