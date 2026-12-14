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
}

override_data {
  target = data.aws_ssm_parameter.dns_zone_id
  values = {
    insecure_value = "Z0123456789ABCDEFGHIJ"
  }
}

variables {
  env          = "dev"
  region       = "us-east-1"
  stack        = "cluster/3-platform"
  cluster_name = "dev-shared"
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
