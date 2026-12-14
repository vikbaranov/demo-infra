data "aws_caller_identity" "current" {}

# The role names and ARNs are not secrets, so insecure_value is used to keep them readable.
data "aws_ssm_parameter" "ecr_push_role_arn" {
  name = "/infra/shared/${var.region}/bootstrap/ecr_push_role_arn"
}

data "aws_ssm_parameter" "ecr_push_role_name" {
  name = "/infra/shared/${var.region}/bootstrap/ecr_push_role_name"
}

data "aws_ssm_parameter" "terraform_plan_role_name" {
  name = "/infra/shared/${var.region}/bootstrap/terraform_plan_role_name"
}
