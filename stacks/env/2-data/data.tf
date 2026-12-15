data "aws_ssm_parameter" "vpc_id" {
  name = "/infra/${var.env}/${var.region}/network/vpc_id"
}

data "aws_ssm_parameter" "database_subnet_ids" {
  name = "/infra/${var.env}/${var.region}/network/database_subnet_ids"
}

data "aws_partition" "current" {}
