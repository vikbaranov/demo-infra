locals {
  node_security_group_id = data.aws_ssm_parameter.node_security_group_id.insecure_value

  # A by-path read marks all values as sensitive. These values are not secrets,
  # and for_each does not accept sensitive values.
  data_parameters = zipmap(
    data.aws_ssm_parameters_by_path.data.names,
    nonsensitive(data.aws_ssm_parameters_by_path.data.values),
  )
  edge_backend_parameters = zipmap(
    data.aws_ssm_parameters_by_path.edge_backends.names,
    nonsensitive(data.aws_ssm_parameters_by_path.edge_backends.values),
  )

  # The parameter name ends with <instance>/<key>.
  db_security_group_ids = {
    for name, value in local.data_parameters :
    reverse(split("/", name))[1] => value if endswith(name, "/db_security_group_id")
  }
  backend_ports = {
    for name, value in local.edge_backend_parameters :
    reverse(split("/", name))[1] => tonumber(value) if endswith(name, "/port")
  }
}

resource "aws_vpc_security_group_ingress_rule" "db_from_nodes" {
  for_each = local.db_security_group_ids

  security_group_id            = each.value
  referenced_security_group_id = local.node_security_group_id
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
  description                  = "PostgreSQL from nodes of ${var.cluster_name}"
}

resource "aws_vpc_security_group_ingress_rule" "nodes_from_alb" {
  for_each = local.backend_ports

  security_group_id            = local.node_security_group_id
  referenced_security_group_id = data.aws_ssm_parameter.alb_security_group_id.insecure_value
  ip_protocol                  = "tcp"
  from_port                    = each.value
  to_port                      = each.value
  description                  = "${each.key} from the load balancer of ${var.env}"
}
