data "aws_ssm_parameters_by_path" "x" {
  path = "/infra/${var.env}/${var.region}/eks/"
}
