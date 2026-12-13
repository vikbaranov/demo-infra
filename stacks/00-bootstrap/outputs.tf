output "github_oidc_provider_arn" {
  description = "ARN of the GitHub Actions OIDC provider."
  value       = aws_iam_openid_connect_provider.github.arn
}

output "terraform_plan_role_arn" {
  description = "ARN of the role assumed by plan workflows."
  value       = aws_iam_role.terraform_plan.arn
}

output "terraform_apply_role_arn" {
  description = "ARN of the role assumed by apply workflows."
  value       = aws_iam_role.terraform_apply.arn
}

output "ecr_push_role_arn" {
  description = "ARN of the role assumed by image and chart publishing workflows."
  value       = aws_iam_role.ecr_push.arn
}

output "restore_check_role_arn" {
  description = "ARN of the role assumed by the database restore check workflow."
  value       = aws_iam_role.restore_check.arn
}
