data "aws_ssm_parameter" "x" {
  name = "/infra/${var.env}/${var.region}/data/db_address"
}
