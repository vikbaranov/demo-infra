locals {
  ssm_prefix = "/infra/${var.env}/${var.region}/bootstrap"

  ssm_values = {
    github_oidc_provider_arn  = aws_iam_openid_connect_provider.github.arn
    terraform_plan_role_arn   = aws_iam_role.terraform_plan.arn
    terraform_plan_role_name  = aws_iam_role.terraform_plan.name
    terraform_apply_role_arn  = aws_iam_role.terraform_apply.arn
    ecr_push_role_arn         = aws_iam_role.ecr_push.arn
    ecr_push_role_name        = aws_iam_role.ecr_push.name
    frontend_deploy_role_arn  = aws_iam_role.frontend_deploy.arn
    frontend_deploy_role_name = aws_iam_role.frontend_deploy.name
  }
}

resource "aws_ssm_parameter" "bootstrap" {
  for_each = local.ssm_values

  name  = "${local.ssm_prefix}/${each.key}"
  type  = "String"
  value = each.value
}
