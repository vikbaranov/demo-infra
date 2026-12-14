data "aws_partition" "current" {}

# The values below are not secrets, so insecure_value is used to keep them readable.
data "aws_ssm_parameter" "vpc_id" {
  name = "/infra/${var.env}/${var.region}/network/vpc_id"
}

data "aws_ssm_parameter" "private_subnet_ids" {
  name = "/infra/${var.env}/${var.region}/network/private_subnet_ids"
}

data "aws_ssm_parameter" "terraform_apply_role_arn" {
  name = "/infra/shared/${var.region}/bootstrap/terraform_apply_role_arn"
}

data "aws_ssm_parameter" "terraform_plan_role_arn" {
  name = "/infra/shared/${var.region}/bootstrap/terraform_plan_role_arn"
}
