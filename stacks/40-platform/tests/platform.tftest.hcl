mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "123456789012"
      arn        = "arn:aws:iam::123456789012:user/terraform"
      user_id    = "AROAEXAMPLE:session"
    }
  }

  mock_data "aws_partition" {
    defaults = {
      partition  = "aws"
      dns_suffix = "amazonaws.com"
    }
  }

  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }

  mock_resource "aws_iam_role" {
    defaults = {
      arn = "arn:aws:iam::123456789012:role/mock"
    }
  }

  mock_resource "aws_iam_policy" {
    defaults = {
      arn = "arn:aws:iam::123456789012:policy/mock"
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
  target = data.aws_ssm_parameter.dns_zone_id
  values = {
    insecure_value = "Z0123456789ABCDEFGHIJ"
  }
}

override_data {
  target = data.aws_ssm_parameter.github_app_secret_arn
  values = {
    insecure_value = "arn:aws:secretsmanager:us-east-1:123456789012:secret:argocd/github-app-AbCdEf"
  }
}

variables {
  env                  = "dev"
  region               = "us-east-1"
  layer                = "40-platform"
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
    })
    error_message = "The cluster secret annotations must come from the caller identity and the SSM parameters."
  }

  assert {
    condition     = nonsensitive(kubernetes_secret_v1.cluster.data["name"]) == "dev-shared" && nonsensitive(kubernetes_secret_v1.cluster.data["server"]) == "https://kubernetes.default.svc"
    error_message = "The cluster secret must register the local API server under the cluster name."
  }
}

run "pod_identity_associations" {
  command = plan

  assert {
    condition = toset(flatten([
      for m in module.pod_identity : [for a in values(m.associations) : "${a.namespace}/${a.service_account}"]
      ])) == toset([
      "external-secrets/external-secrets",
      "kube-system/aws-load-balancer-controller",
      "external-dns/external-dns",
      "logging/fluent-bit",
      "kyverno/kyverno-admission-controller",
      "monitoring/kube-prometheus-stack-grafana",
    ]) && length(flatten([for m in module.pod_identity : values(m.associations)])) == 6
    error_message = "Exactly six Pod Identity associations with the documented namespace/service account pairs are required."
  }

  assert {
    condition     = alltrue(flatten([for m in module.pod_identity : [for a in values(m.associations) : a.cluster_name == "dev-shared"]]))
    error_message = "Associations must target cluster_name."
  }
}

run "external_dns_single_zone" {
  command = plan

  assert {
    condition = toset(flatten([
      for s in jsondecode(local.pod_identities["external-dns"].policy).Statement : s.Resource if s.Resource != "*"
    ])) == toset(["arn:aws:route53:::hostedzone/Z0123456789ABCDEFGHIJ"])
    error_message = "ExternalDNS may only touch the zone from SSM."
  }

  assert {
    condition = alltrue([
      for s in jsondecode(local.pod_identities["external-dns"].policy).Statement :
      s.Resource != "*" || s.Action == ["route53:ListHostedZones"]
    ])
    error_message = "Only route53:ListHostedZones may use a wildcard resource."
  }
}

run "external_secrets_scoped" {
  command = plan

  assert {
    condition = anytrue([
      for s in jsondecode(local.pod_identities["eso"].policy).Statement :
      toset(s.Action) == toset(["ecr:BatchGetImage", "ecr:GetDownloadUrlForLayer"])
      && toset(flatten([s.Resource])) == toset(["arn:aws:ecr:us-east-1:123456789012:repository/charts/*"])
    ])
    error_message = "The ECR token External Secrets generates for ArgoCD must be able to pull charts/* and nothing else."
  }

  assert {
    condition = alltrue([
      for s in jsondecode(local.pod_identities["eso"].policy).Statement :
      !contains(flatten([s.Resource]), "*") || alltrue([
        for a in s.Action : !startswith(a, "secretsmanager:") || contains(["secretsmanager:ListSecrets", "secretsmanager:BatchGetSecretValue"], a)
      ])
    ])
    error_message = "External Secrets may only list secrets on every resource."
  }

  assert {
    condition = toset(flatten([
      for s in jsondecode(local.pod_identities["eso"].policy).Statement : s.Resource if contains(s.Action, "secretsmanager:GetSecretValue")
      ])) == toset([
      "arn:aws:secretsmanager:us-east-1:123456789012:secret:argocd/*",
      "arn:aws:secretsmanager:us-east-1:123456789012:secret:alertmanager/*",
      "arn:aws:secretsmanager:us-east-1:123456789012:secret:apps/*",
      "arn:aws:secretsmanager:us-east-1:123456789012:secret:rds!*",
    ])
    error_message = "External Secrets may read only the argocd/, alertmanager/, apps/ and RDS-managed secrets."
  }

  assert {
    condition = anytrue([
      for s in jsondecode(local.pod_identities["eso"].policy).Statement :
      contains(s.Action, "ssm:GetParameter*") && s.Resource == ["arn:aws:ssm:us-east-1:123456789012:parameter/infra/dev/us-east-1/*"]
    ])
    error_message = "External Secrets must read SSM parameters only under /infra/<env>/<region>/."
  }
}

run "fluent_bit_and_kyverno_scoped" {
  command = plan

  assert {
    condition = flatten([
      for s in jsondecode(local.pod_identities["fluent-bit"].policy).Statement : s.Resource
    ]) == ["arn:aws:logs:us-east-1:123456789012:log-group:/eks/dev-shared/*"]
    error_message = "Fluent Bit may write only to /eks/<cluster>/ log groups."
  }

  assert {
    condition = toset(flatten([
      for s in jsondecode(local.pod_identities["kyverno"].policy).Statement : s.Action
    ])) == toset(["ecr:GetAuthorizationToken", "ecr:BatchGetImage", "ecr:GetDownloadUrlForLayer"])
    error_message = "Kyverno must get ECR read access only."
  }

  assert {
    condition     = local.pod_identities["lbc"].policy == null
    error_message = "The load balancer controller uses the module's built-in policy."
  }
}

run "grafana_read_only" {
  command = plan

  assert {
    condition = alltrue(flatten([
      for s in jsondecode(local.pod_identities["grafana"].policy).Statement : [
        for a in s.Action : can(regex("^(cloudwatch|ec2|tag|logs):(Describe|Get|List|Filter|StartQuery$|StopQuery$)", a))
      ]
    ]))
    error_message = "Grafana may only read CloudWatch metrics and logs."
  }

  assert {
    condition = alltrue([
      for s in jsondecode(local.pod_identities["grafana"].policy).Statement :
      s.Resource != "*" || alltrue([for a in s.Action : !contains(["logs:StartQuery", "logs:GetLogEvents", "logs:FilterLogEvents"], a)])
    ])
    error_message = "Reading log events must be limited to the account and region log groups."
  }

  assert {
    condition = toset(flatten([
      for s in jsondecode(local.pod_identities["grafana"].policy).Statement : s.Resource if s.Resource != "*"
    ])) == toset(["arn:aws:logs:us-east-1:123456789012:log-group:*"])
    error_message = "Grafana log access must be scoped to the account and region."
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
