locals {
  account_id = data.aws_caller_identity.current.account_id
  oidc_host  = "token.actions.githubusercontent.com"
  state_arn  = "arn:aws:s3:::demo-tfstate-${local.account_id}"
  ecr_arn    = "arn:aws:ecr:${var.region}:${local.account_id}:repository"
  # Repositories with immutable OIDC subjects: repo:<owner>@<owner-id>/<repo>@<repo-id>.
  gh_repo     = { for r, id in var.github_repo_ids : r => "repo:${var.github_owner}@${var.github_owner_id}/${r}@${id}" }
  oidc_arn    = aws_iam_openid_connect_provider.github.arn
  ecr_repos   = ["backend", "migrations", "charts/app"]
  max_session = 3600

  # Trust policies are built with jsonencode (not a policy document data source) so tests can decode them.
  plan_trust = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRoleWithWebIdentity"
      Principal = { Federated = local.oidc_arn }
      Condition = {
        StringEquals = {
          "${local.oidc_host}:aud" = "sts.amazonaws.com"
          "${local.oidc_host}:sub" = [
            "${local.gh_repo["demo-infra"]}:pull_request",
            "${local.gh_repo["demo-infra"]}:ref:refs/heads/main",
          ]
        }
      }
    }]
  })

  apply_trust = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRoleWithWebIdentity"
      Principal = { Federated = local.oidc_arn }
      Condition = {
        StringEquals = {
          "${local.oidc_host}:aud" = "sts.amazonaws.com"
          "${local.oidc_host}:sub" = [
            "${local.gh_repo["demo-infra"]}:environment:dev",
            "${local.gh_repo["demo-infra"]}:environment:shared",
          ]
        }
      }
    }]
  })

  # The tag pattern needs StringLike, so it lives in its own statement; the branch stays an exact match.
  ecr_push_trust = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect    = "Allow"
        Action    = "sts:AssumeRoleWithWebIdentity"
        Principal = { Federated = local.oidc_arn }
        Condition = {
          StringEquals = {
            "${local.oidc_host}:aud" = "sts.amazonaws.com"
            "${local.oidc_host}:sub" = ["${local.gh_repo["realworld-backend-go"]}:ref:refs/heads/main"]
          }
        }
      },
      {
        Effect    = "Allow"
        Action    = "sts:AssumeRoleWithWebIdentity"
        Principal = { Federated = local.oidc_arn }
        Condition = {
          StringEquals = {
            "${local.oidc_host}:aud" = "sts.amazonaws.com"
          }
          StringLike = {
            "${local.oidc_host}:sub" = ["${local.gh_repo["demo-helm-charts"]}:ref:refs/tags/v*"]
          }
        }
      },
    ]
  })

  restore_check_trust = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRoleWithWebIdentity"
      Principal = { Federated = local.oidc_arn }
      Condition = {
        StringEquals = {
          "${local.oidc_host}:aud" = "sts.amazonaws.com"
          "${local.oidc_host}:sub" = ["${local.gh_repo["demo-infra"]}:ref:refs/heads/main"]
        }
      }
    }]
  })

  # Plan runs with read-only access; it still has to take the S3 state lock file.
  plan_lock_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["s3:PutObject", "s3:DeleteObject"]
      Resource = ["${local.state_arn}/*.tflock"]
    }]
  })

  ecr_push_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["ecr:GetAuthorizationToken"]
        Resource = "*"
      },
      {
        Effect = "Allow"
        Action = [
          "ecr:BatchCheckLayerAvailability",
          "ecr:BatchGetImage",
          "ecr:CompleteLayerUpload",
          "ecr:GetDownloadUrlForLayer",
          "ecr:InitiateLayerUpload",
          "ecr:PutImage",
          "ecr:UploadLayerPart",
        ]
        Resource = [for r in local.ecr_repos : "${local.ecr_arn}/${r}"]
      },
    ]
  })

  # Everything the check creates is named restore-check-*; the 30-data layer of each environment owns the rest.
  restore_check_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ReadEnvironment"
        Effect   = "Allow"
        Action   = "ssm:GetParametersByPath"
        Resource = "arn:aws:ssm:*:${local.account_id}:parameter/infra/*/*/data"
      },
      {
        Sid      = "Describe"
        Effect   = "Allow"
        Action   = ["rds:DescribeDBInstances", "rds:DescribeDBSnapshots"]
        Resource = "*"
      },
      {
        Sid    = "Restore"
        Effect = "Allow"
        Action = ["rds:RestoreDBInstanceFromDBSnapshot", "rds:AddTagsToResource"]
        Resource = [
          "arn:aws:rds:*:${local.account_id}:db:restore-check-*",
          "arn:aws:rds:*:${local.account_id}:snapshot:rds:*",
          "arn:aws:rds:*:${local.account_id}:subgrp:*",
          "arn:aws:rds:*:${local.account_id}:pg:*",
          "arn:aws:rds:*:${local.account_id}:og:*",
        ]
      },
      {
        Sid      = "ManageTemporaryInstance"
        Effect   = "Allow"
        Action   = ["rds:ModifyDBInstance", "rds:DeleteDBInstance"]
        Resource = "arn:aws:rds:*:${local.account_id}:db:restore-check-*"
      },
      {
        Sid      = "SetPassword"
        Effect   = "Allow"
        Action   = "secretsmanager:PutSecretValue"
        Resource = "arn:aws:secretsmanager:*:${local.account_id}:secret:restore-check/*"
      },
      {
        Sid      = "RunSmokeQuery"
        Effect   = "Allow"
        Action   = "ecs:RunTask"
        Resource = "arn:aws:ecs:*:${local.account_id}:task-definition/restore-check-*:*"
        Condition = {
          ArnLike = { "ecs:cluster" = "arn:aws:ecs:*:${local.account_id}:cluster/restore-check-*" }
        }
      },
      {
        Sid      = "WatchSmokeQuery"
        Effect   = "Allow"
        Action   = ["ecs:DescribeTasks", "ecs:StopTask"]
        Resource = "arn:aws:ecs:*:${local.account_id}:task/restore-check-*/*"
      },
      {
        Sid      = "PassTaskRole"
        Effect   = "Allow"
        Action   = "iam:PassRole"
        Resource = "arn:aws:iam::${local.account_id}:role/restore-check-*"
        Condition = {
          StringEquals = { "iam:PassedToService" = "ecs-tasks.amazonaws.com" }
        }
      },
      {
        Sid      = "ReadSmokeQueryLogs"
        Effect   = "Allow"
        Action   = "logs:GetLogEvents"
        Resource = "arn:aws:logs:*:${local.account_id}:log-group:/ecs/restore-check-*:log-stream:*"
      },
    ]
  })
}

resource "aws_iam_role" "terraform_plan" {
  name                 = "terraform-plan"
  assume_role_policy   = local.plan_trust
  max_session_duration = local.max_session
}

resource "aws_iam_role_policy_attachment" "terraform_plan_readonly" {
  role       = aws_iam_role.terraform_plan.name
  policy_arn = "arn:aws:iam::aws:policy/ReadOnlyAccess"
}

resource "aws_iam_role_policy" "terraform_plan_lock" {
  name   = "state-lock"
  role   = aws_iam_role.terraform_plan.id
  policy = local.plan_lock_policy
}

resource "aws_iam_role" "terraform_apply" {
  name                 = "terraform-apply"
  assume_role_policy   = local.apply_trust
  max_session_duration = local.max_session
}

# Known gap: full admin is broader than apply needs; to be narrowed later.
resource "aws_iam_role_policy_attachment" "terraform_apply_admin" {
  role       = aws_iam_role.terraform_apply.name
  policy_arn = "arn:aws:iam::aws:policy/AdministratorAccess"
}

resource "aws_iam_role" "ecr_push" {
  name                 = "ecr-push"
  assume_role_policy   = local.ecr_push_trust
  max_session_duration = local.max_session
}

resource "aws_iam_role_policy" "ecr_push" {
  name   = "ecr-push"
  role   = aws_iam_role.ecr_push.id
  policy = local.ecr_push_policy
}

resource "aws_iam_role" "restore_check" {
  name                 = "restore-check"
  assume_role_policy   = local.restore_check_trust
  max_session_duration = local.max_session
}

resource "aws_iam_role_policy" "restore_check" {
  name   = "restore-check"
  role   = aws_iam_role.restore_check.id
  policy = local.restore_check_policy
}
