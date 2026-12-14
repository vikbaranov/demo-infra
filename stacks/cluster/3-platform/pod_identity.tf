locals {
  secrets_arn_prefix = "arn:${local.partition}:secretsmanager:${var.region}:${local.account_id}:secret"

  # The controller only binds pods to target groups that the edge stack owns.
  lbc_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "DescribeTargets"
        Effect = "Allow"
        Action = [
          "elasticloadbalancing:DescribeTargetGroups",
          "elasticloadbalancing:DescribeTargetGroupAttributes",
          "elasticloadbalancing:DescribeTargetHealth",
        ]
        Resource = "*"
      },
      {
        Sid      = "RegisterTargets"
        Effect   = "Allow"
        Action   = ["elasticloadbalancing:RegisterTargets", "elasticloadbalancing:DeregisterTargets"]
        Resource = ["arn:${local.partition}:elasticloadbalancing:${var.region}:${local.account_id}:targetgroup/${var.env}-*/*"]
      },
      {
        Sid    = "DescribeNetwork"
        Effect = "Allow"
        Action = [
          "ec2:DescribeAvailabilityZones",
          "ec2:DescribeInstances",
          "ec2:DescribeNetworkInterfaces",
          "ec2:DescribeSecurityGroups",
          "ec2:DescribeSubnets",
          "ec2:DescribeVpcs",
        ]
        Resource = "*"
      },
    ]
  })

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
            Resource = [
              "${local.secrets_arn_prefix}:argocd/*",
              "${local.secrets_arn_prefix}:alertmanager/*",
              "${local.secrets_arn_prefix}:apps/${var.env}/*",
            ]
          },
          {
            # rds!* covers the master user secrets that RDS creates and rotates.
            # RDS puts the ARN of the database instance in a tag of each secret.
            Sid      = "ReadDatabaseSecrets"
            Effect   = "Allow"
            Action   = ["secretsmanager:GetSecretValue", "secretsmanager:DescribeSecret"]
            Resource = ["${local.secrets_arn_prefix}:rds!*"]
            Condition = {
              StringLike = {
                "secretsmanager:ResourceTag/aws:rds:primaryDBInstanceArn" = "arn:${local.partition}:rds:${var.region}:${local.account_id}:db:${var.env}-*"
              }
            }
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
      policy          = local.lbc_policy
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

  attach_custom_policy    = true
  source_policy_documents = [each.value.policy]

  associations = {
    this = {
      cluster_name    = var.cluster_name
      namespace       = each.value.namespace
      service_account = each.value.service_account
    }
  }
}
