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

  frontend_deploy_trust = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRoleWithWebIdentity"
      Principal = { Federated = local.oidc_arn }
      Condition = {
        StringEquals = {
          "${local.oidc_host}:aud" = "sts.amazonaws.com"
          "${local.oidc_host}:sub" = ["${local.gh_repo["angular-realworld-example-app"]}:ref:refs/heads/main"]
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

  # The plan of 45-gitops opens this secret as an ephemeral value. ReadOnlyAccess does not allow GetSecretValue.
  plan_secrets_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["secretsmanager:GetSecretValue"]
      Resource = ["arn:aws:secretsmanager:${var.region}:${local.account_id}:secret:argocd/github-app-*"]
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

resource "aws_iam_role_policy" "terraform_plan_secrets" {
  name   = "bootstrap-secrets"
  role   = aws_iam_role.terraform_plan.id
  policy = local.plan_secrets_policy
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

# Permissions are attached by each environment's 50-edge layer, scoped to its bucket and distribution.
resource "aws_iam_role" "frontend_deploy" {
  name                 = "frontend-deploy"
  assume_role_policy   = local.frontend_deploy_trust
  max_session_duration = local.max_session
}
