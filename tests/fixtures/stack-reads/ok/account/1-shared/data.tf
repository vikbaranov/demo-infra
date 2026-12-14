data "aws_ssm_parameter" "x" {
  name = "/infra/shared/${var.region}/bootstrap/role_arn"
}
