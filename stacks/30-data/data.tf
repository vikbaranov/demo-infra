# The values below are not secrets, so insecure_value is used to keep them readable.
data "aws_ssm_parameter" "vpc_id" {
  name = "/infra/${var.env}/${var.region}/network/vpc_id"
}

data "aws_ssm_parameter" "database_subnet_ids" {
  name = "/infra/${var.env}/${var.region}/network/database_subnet_ids"
}

data "aws_ssm_parameters_by_path" "eks" {
  path      = "/infra/${var.env}/${var.region}/eks/"
  recursive = true
}

data "aws_ssm_parameter" "private_subnet_ids" {
  name = "/infra/${var.env}/${var.region}/network/private_subnet_ids"
}
