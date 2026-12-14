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

variables {
  env          = "dev"
  region       = "us-east-1"
  stack        = "cluster/3-platform"
  cluster_name = "dev-shared"
}

override_data {
  target = data.aws_ssm_parameter.node_security_group_id
  values = {
    insecure_value = "sg-0aaaaaaaaaaaaaaaa"
  }
}

override_data {
  target = data.aws_ssm_parameter.alb_security_group_id
  values = {
    insecure_value = "sg-0bbbbbbbbbbbbbbbb"
  }
}

override_data {
  target = data.aws_ssm_parameters_by_path.data
  values = {
    names = [
      "/infra/dev/us-east-1/data/audit/db_address",
      "/infra/dev/us-east-1/data/audit/db_security_group_id",
      "/infra/dev/us-east-1/data/realworld/db_port",
      "/infra/dev/us-east-1/data/realworld/db_security_group_id",
    ]
    values = [
      "audit.example.us-east-1.rds.amazonaws.com",
      "sg-0cccccccccccccccc",
      "5432",
      "sg-0dddddddddddddddd",
    ]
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

run "pod_identity_associations" {
  command = plan

  assert {
    condition     = !contains(keys(module.pod_identity), "external-dns")
    error_message = "The stack must not create a role for ExternalDNS."
  }

  assert {
    condition = toset(flatten([
      for m in module.pod_identity : [for a in values(m.associations) : "${a.namespace}/${a.service_account}"]
      ])) == toset([
      "external-secrets/external-secrets",
      "kube-system/aws-load-balancer-controller",
      "logging/fluent-bit",
      "kyverno/kyverno-admission-controller",
      "monitoring/kube-prometheus-stack-grafana",
    ]) && length(flatten([for m in module.pod_identity : values(m.associations)])) == 5
    error_message = "Exactly five Pod Identity associations with the documented namespace/service account pairs are required."
  }

  assert {
    condition     = alltrue(flatten([for m in module.pod_identity : [for a in values(m.associations) : a.cluster_name == "dev-shared"]]))
    error_message = "Associations must target cluster_name."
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
      "arn:aws:secretsmanager:us-east-1:123456789012:secret:apps/dev/*",
      "arn:aws:secretsmanager:us-east-1:123456789012:secret:rds!*",
    ])
    error_message = "External Secrets may read only the argocd/, alertmanager/, apps/<env>/ and RDS-managed secrets."
  }

  assert {
    condition = [
      for s in jsondecode(local.pod_identities["eso"].policy).Statement : {
        resource  = s.Resource
        condition = s.Condition
      } if s.Sid == "ReadDatabaseSecrets"
      ] == [{
        resource = ["arn:aws:secretsmanager:us-east-1:123456789012:secret:rds!*"]
        condition = {
          StringLike = {
            "secretsmanager:ResourceTag/aws:rds:primaryDBInstanceArn" = "arn:aws:rds:us-east-1:123456789012:db:dev-*"
          }
        }
    }]
    error_message = "External Secrets may read the RDS-managed secrets only of the database instances of the environment."
  }

  assert {
    condition = alltrue([
      for s in jsondecode(local.pod_identities["eso"].policy).Statement :
      !contains(flatten([s.Resource]), "arn:aws:secretsmanager:us-east-1:123456789012:secret:rds!*") || s.Sid == "ReadDatabaseSecrets"
    ])
    error_message = "Only the statement with the instance tag condition may give access to the RDS-managed secrets."
  }

  assert {
    condition = anytrue([
      for s in jsondecode(local.pod_identities["eso"].policy).Statement :
      contains(s.Action, "ssm:GetParameter*") && s.Resource == ["arn:aws:ssm:us-east-1:123456789012:parameter/infra/dev/us-east-1/*"]
    ])
    error_message = "External Secrets must read SSM parameters only under /infra/<env>/<region>/."
  }
}

run "load_balancer_controller_registers_targets_only" {
  command = plan

  assert {
    condition = alltrue(flatten([
      for s in jsondecode(local.pod_identities["lbc"].policy).Statement : [
        for a in s.Action : can(regex("^(elasticloadbalancing|ec2):Describe", a)) || contains([
          "elasticloadbalancing:RegisterTargets",
          "elasticloadbalancing:DeregisterTargets",
        ], a)
      ]
    ]))
    error_message = "The load balancer controller may only describe resources and register or deregister targets."
  }

  assert {
    condition = [
      for s in jsondecode(local.pod_identities["lbc"].policy).Statement : s.Resource if s.Sid == "RegisterTargets"
    ] == [["arn:aws:elasticloadbalancing:us-east-1:123456789012:targetgroup/dev-*/*"]]
    error_message = "The load balancer controller may register targets only in the target groups of the environment."
  }

  assert {
    condition = alltrue([
      for s in jsondecode(local.pod_identities["lbc"].policy).Statement :
      !contains(flatten([s.Resource]), "*") || alltrue([for a in s.Action : can(regex(":Describe", a))])
    ])
    error_message = "Only describe actions may use a wildcard resource."
  }
}

run "security_group_rules" {
  command = plan

  assert {
    condition     = keys(aws_vpc_security_group_ingress_rule.db_from_nodes) == ["audit", "realworld"]
    error_message = "Each database of the environment must get one rule and other data parameters must not create rules."
  }

  assert {
    condition = {
      for k, r in aws_vpc_security_group_ingress_rule.db_from_nodes : k => r.security_group_id
      } == {
      audit     = "sg-0cccccccccccccccc"
      realworld = "sg-0dddddddddddddddd"
    }
    error_message = "Each rule must be on the security group of its database."
  }

  assert {
    condition = alltrue([
      for r in aws_vpc_security_group_ingress_rule.db_from_nodes :
      r.referenced_security_group_id == "sg-0aaaaaaaaaaaaaaaa" && r.ip_protocol == "tcp" && r.from_port == 5432 && r.to_port == 5432
      && r.description == "PostgreSQL from nodes of dev-shared"
    ])
    error_message = "The database rules must open only PostgreSQL to the node security group of the cluster."
  }

  assert {
    condition     = keys(aws_vpc_security_group_ingress_rule.nodes_from_alb) == ["backend"]
    error_message = "Each backend of the load balancer must get one rule."
  }

  assert {
    condition = (
      aws_vpc_security_group_ingress_rule.nodes_from_alb["backend"].security_group_id == "sg-0aaaaaaaaaaaaaaaa"
      && aws_vpc_security_group_ingress_rule.nodes_from_alb["backend"].referenced_security_group_id == "sg-0bbbbbbbbbbbbbbbb"
      && aws_vpc_security_group_ingress_rule.nodes_from_alb["backend"].ip_protocol == "tcp"
      && aws_vpc_security_group_ingress_rule.nodes_from_alb["backend"].from_port == 8080
      && aws_vpc_security_group_ingress_rule.nodes_from_alb["backend"].to_port == 8080
      && aws_vpc_security_group_ingress_rule.nodes_from_alb["backend"].description == "backend from the load balancer of dev"
    )
    error_message = "The node rule must open only the backend port to the load balancer security group."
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
