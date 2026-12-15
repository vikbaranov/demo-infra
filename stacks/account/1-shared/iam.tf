locals {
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
        Resource = [for r in aws_ecr_repository.this : r.arn]
      },
    ]
  })

  # The plan of cluster/4-gitops opens this secret as an ephemeral value. ReadOnlyAccess does not allow GetSecretValue.
  plan_github_app_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["secretsmanager:GetSecretValue"]
      Resource = [aws_secretsmanager_secret.this["argocd/github-app"].arn]
    }]
  })
}

resource "aws_iam_role_policy" "ecr_push" {
  name   = "ecr-push"
  role   = data.aws_ssm_parameter.ecr_push_role_name.insecure_value
  policy = local.ecr_push_policy
}

resource "aws_iam_role_policy" "plan_github_app" {
  name   = "argocd-github-app"
  role   = data.aws_ssm_parameter.terraform_plan_role_name.insecure_value
  policy = local.plan_github_app_policy
}

resource "aws_iam_service_linked_role" "spot" {
  aws_service_name = "spot.amazonaws.com"
}
