locals {
  ssm_prefix = "/infra/${var.env}/${var.region}/data"

  ssm_values = merge([
    for k, v in var.databases : {
      "${k}/db_address"           = module.db[k].db_instance_address
      "${k}/db_port"              = tostring(module.db[k].db_instance_port)
      "${k}/db_name"              = v.db_name
      "${k}/db_master_secret_arn" = module.db[k].db_instance_master_user_secret_arn
      "${k}/db_security_group_id" = aws_security_group.postgres[k].id
    }
  ]...)
}

resource "aws_ssm_parameter" "data" {
  for_each = local.ssm_values

  name  = "${local.ssm_prefix}/${each.key}"
  type  = "String"
  value = each.value
}
