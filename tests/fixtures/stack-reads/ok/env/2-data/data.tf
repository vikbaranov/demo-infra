data "aws_ssm_parameter" "x" {
  name = "/infra/${var.env}/${var.region}/network/vpc_id"
}
