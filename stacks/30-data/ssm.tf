locals {
  ssm_prefix = "/infra/${var.env}/${var.region}/data"

  ssm_values = {
    db_address           = module.db.db_instance_address
    db_port              = tostring(module.db.db_instance_port)
    db_name              = var.db_name
    db_master_secret_arn = module.db.db_instance_master_user_secret_arn
    db_security_group_id = aws_security_group.postgres.id

    db_instance_identifier  = module.db.db_instance_identifier
    db_instance_class       = var.instance_class
    db_subnet_group_name    = module.db.db_subnet_group_id
    db_parameter_group_name = aws_db_parameter_group.postgres.name

    restore_check_cluster                = aws_ecs_cluster.restore_check.name
    restore_check_task_definition        = aws_ecs_task_definition.restore_check.family
    restore_check_subnet_ids             = data.aws_ssm_parameter.private_subnet_ids.insecure_value
    restore_check_task_security_group_id = aws_security_group.restore_check_task.id
    restore_check_db_security_group_id   = aws_security_group.restore_check_db.id
    restore_check_secret_arn             = aws_secretsmanager_secret.restore_check.arn
    restore_check_log_group              = aws_cloudwatch_log_group.restore_check.name
  }
}

resource "aws_ssm_parameter" "data" {
  for_each = local.ssm_values

  name  = "${local.ssm_prefix}/${each.key}"
  type  = "String"
  value = each.value
}
