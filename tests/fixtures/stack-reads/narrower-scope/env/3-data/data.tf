data "aws_ssm_parameter" "x" {
  name = "/infra/${var.env}/${var.region}/eks/${var.cluster_name}/node_security_group_id"
}
