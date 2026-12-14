# The values below are not secrets, so insecure_value is used to keep them readable.
data "aws_ssm_parameter" "node_security_group_id" {
  name = "/infra/${var.env}/${var.region}/eks/${var.cluster_name}/node_security_group_id"
}

data "aws_ssm_parameter" "alb_security_group_id" {
  name = "/infra/${var.env}/${var.region}/edge/alb_security_group_id"
}

data "aws_ssm_parameters_by_path" "data" {
  path      = "/infra/${var.env}/${var.region}/data/"
  recursive = true
}

data "aws_ssm_parameters_by_path" "edge_backends" {
  path      = "/infra/${var.env}/${var.region}/edge/backends/"
  recursive = true
}

data "aws_partition" "current" {}

data "aws_caller_identity" "current" {}

locals {
  partition  = data.aws_partition.current.partition
  account_id = data.aws_caller_identity.current.account_id
}
