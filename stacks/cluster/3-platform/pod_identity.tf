locals {
  secrets_arn_prefix = "arn:${local.partition}:secretsmanager:${var.region}:${local.account_id}:secret"

  pod_identities = {
    eso = {
      namespace       = "external-secrets"
      service_account = "external-secrets"
      policy = jsonencode({
        Version = "2012-10-17"
        Statement = [
          {
            Sid    = "ReadSecrets"
            Effect = "Allow"
            Action = ["secretsmanager:GetSecretValue", "secretsmanager:DescribeSecret"]
            # rds!* covers the master user secrets that RDS creates and rotates.
            Resource = [
              "${local.secrets_arn_prefix}:argocd/*",
              "${local.secrets_arn_prefix}:alertmanager/*",
              "${local.secrets_arn_prefix}:apps/*",
              "${local.secrets_arn_prefix}:rds!*",
            ]
          },
          {
            Sid      = "FindSecrets"
            Effect   = "Allow"
            Action   = ["secretsmanager:ListSecrets", "secretsmanager:BatchGetSecretValue"]
            Resource = "*"
          },
          {
            Sid      = "ReadParameters"
            Effect   = "Allow"
            Action   = ["ssm:GetParameter*"]
            Resource = ["arn:${local.partition}:ssm:${var.region}:${local.account_id}:parameter/infra/${var.env}/${var.region}/*"]
          },
          {
            Sid      = "EcrAuthorizationToken"
            Effect   = "Allow"
            Action   = ["ecr:GetAuthorizationToken"]
            Resource = "*"
          },
          {
            # The ECR token generated for ArgoCD carries this role's permissions.
            Sid      = "PullCharts"
            Effect   = "Allow"
            Action   = ["ecr:BatchGetImage", "ecr:GetDownloadUrlForLayer"]
            Resource = ["arn:${local.partition}:ecr:${var.region}:${local.account_id}:repository/charts/*"]
          },
        ]
      })
    }

    lbc = {
      namespace       = "kube-system"
      service_account = "aws-load-balancer-controller"
      policy          = null
    }

    external-dns = {
      namespace       = "external-dns"
      service_account = "external-dns"
      policy = jsonencode({
        Version = "2012-10-17"
        Statement = [
          {
            Sid    = "ManageZoneRecords"
            Effect = "Allow"
            Action = [
              "route53:ChangeResourceRecordSets",
              "route53:ListResourceRecordSets",
              "route53:ListTagsForResource",
              "route53:ListTagsForResources",
            ]
            Resource = [local.zone_arn]
          },
          {
            Sid      = "ListZones"
            Effect   = "Allow"
            Action   = ["route53:ListHostedZones"]
            Resource = "*"
          },
        ]
      })
    }

    fluent-bit = {
      namespace       = "logging"
      service_account = "fluent-bit"
      policy = jsonencode({
        Version = "2012-10-17"
        Statement = [
          {
            Sid    = "WriteClusterLogs"
            Effect = "Allow"
            Action = [
              "logs:CreateLogGroup",
              "logs:CreateLogStream",
              "logs:PutLogEvents",
              "logs:DescribeLogStreams",
              "logs:PutRetentionPolicy",
            ]
            Resource = ["arn:${local.partition}:logs:${var.region}:${local.account_id}:log-group:/eks/${var.cluster_name}/*"]
          },
        ]
      })
    }

    kyverno = {
      namespace       = "kyverno"
      service_account = "kyverno-admission-controller"
      policy = jsonencode({
        Version = "2012-10-17"
        Statement = [
          {
            Sid      = "EcrAuthorizationToken"
            Effect   = "Allow"
            Action   = ["ecr:GetAuthorizationToken"]
            Resource = "*"
          },
          {
            Sid      = "PullImages"
            Effect   = "Allow"
            Action   = ["ecr:BatchGetImage", "ecr:GetDownloadUrlForLayer"]
            Resource = ["arn:${local.partition}:ecr:${var.region}:${local.account_id}:repository/*"]
          },
        ]
      })
    }

    grafana = {
      namespace       = "monitoring"
      service_account = "kube-prometheus-stack-grafana"
      policy = jsonencode({
        Version = "2012-10-17"
        Statement = [
          {
            # These read actions do not support resource-level permissions.
            Sid    = "ReadMetricsAndQueryResults"
            Effect = "Allow"
            Action = [
              "cloudwatch:DescribeAlarmHistory",
              "cloudwatch:DescribeAlarms",
              "cloudwatch:DescribeAlarmsForMetric",
              "cloudwatch:GetInsightRuleReport",
              "cloudwatch:GetMetricData",
              "cloudwatch:ListMetrics",
              "ec2:DescribeInstances",
              "ec2:DescribeRegions",
              "ec2:DescribeTags",
              "tag:GetResources",
              "logs:DescribeQueries",
              "logs:GetQueryResults",
              "logs:StopQuery",
            ]
            Resource = "*"
          },
          {
            Sid    = "ReadLogs"
            Effect = "Allow"
            Action = [
              "logs:DescribeLogGroups",
              "logs:FilterLogEvents",
              "logs:GetLogEvents",
              "logs:GetLogGroupFields",
              "logs:StartQuery",
            ]
            Resource = ["arn:${local.partition}:logs:${var.region}:${local.account_id}:log-group:*"]
          },
        ]
      })
    }
  }
}

module "pod_identity" {
  source  = "terraform-aws-modules/eks-pod-identity/aws"
  version = "2.12.0"

  for_each = local.pod_identities

  name = "${var.cluster_name}-${each.key}"

  attach_aws_lb_controller_policy = each.key == "lbc"

  attach_custom_policy    = each.value.policy != null
  source_policy_documents = each.value.policy != null ? [each.value.policy] : []

  associations = {
    this = {
      cluster_name    = var.cluster_name
      namespace       = each.value.namespace
      service_account = each.value.service_account
    }
  }
}
