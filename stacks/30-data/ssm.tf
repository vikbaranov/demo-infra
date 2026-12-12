locals {
  ssm_prefix = "/infra/${var.env}/${var.region}/data"

  ssm_values = {
    db_address           = module.db.db_instance_address
    db_port              = tostring(module.db.db_instance_port)
    db_name              = var.db_name
    db_master_secret_arn = module.db.db_instance_master_user_secret_arn
    db_security_group_id = aws_security_group.postgres.id
  }
}

resource "aws_ssm_parameter" "data" {
  for_each = local.ssm_values

  name  = "${local.ssm_prefix}/${each.key}"
  type  = "String"
  value = each.value
}
