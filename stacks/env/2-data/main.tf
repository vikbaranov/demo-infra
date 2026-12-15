locals {
  # Instance-level module arguments, grouped so the tests can read them.
  db = {
    manage_master_user_password = true
    storage_encrypted           = true
    publicly_accessible         = false

    # RDS keeps the automated backups after the instance is deleted, until the retention period ends.
    delete_automated_backups = false

    enabled_cloudwatch_logs_exports        = ["postgresql", "upgrade"]
    cloudwatch_log_group_retention_in_days = { for k, v in var.databases : k => v.log_retention_days }
    backup_retention_period                = { for k, v in var.databases : k => v.backup_retention_days }
  }

  parameters = {
    for k, v in var.databases : k => {
      # AWS reports rds.force_ssl with the apply method pending-reboot. Another apply method causes a permanent diff.
      "rds.force_ssl"            = { value = "1", apply_method = "pending-reboot" }
      log_min_duration_statement = { value = tostring(v.log_min_duration_statement), apply_method = "immediate" }
    }
  }
}

resource "aws_security_group" "postgres" {
  for_each = var.databases

  name_prefix = "${var.env}-${each.key}-"
  description = "PostgreSQL access from the clusters of the environment"
  vpc_id      = data.aws_ssm_parameter.vpc_id.insecure_value
  egress      = []

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_db_parameter_group" "postgres" {
  for_each = var.databases

  name_prefix = "${var.env}-${each.key}-"
  family      = "postgres${each.value.postgres_version}"

  dynamic "parameter" {
    for_each = local.parameters[each.key]

    content {
      name         = parameter.key
      value        = parameter.value.value
      apply_method = parameter.value.apply_method
    }
  }

  lifecycle {
    create_before_destroy = true
  }
}

module "db" {
  source  = "terraform-aws-modules/rds/aws"
  version = "7.2.2"

  for_each = var.databases

  identifier = "${var.env}-${each.key}"

  engine            = "postgres"
  engine_version    = each.value.postgres_version
  instance_class    = each.value.instance_class
  storage_type      = "gp3"
  allocated_storage = each.value.allocated_storage
  multi_az          = each.value.multi_az

  db_name = each.value.db_name
  port    = 5432

  username                    = "realworld_admin"
  manage_master_user_password = local.db.manage_master_user_password
  storage_encrypted           = local.db.storage_encrypted
  publicly_accessible         = local.db.publicly_accessible

  create_db_subnet_group = true
  subnet_ids             = jsondecode(data.aws_ssm_parameter.database_subnet_ids.insecure_value)
  vpc_security_group_ids = [aws_security_group.postgres[each.key].id]

  create_db_parameter_group = false
  parameter_group_name      = aws_db_parameter_group.postgres[each.key].name

  enabled_cloudwatch_logs_exports        = local.db.enabled_cloudwatch_logs_exports
  create_cloudwatch_log_group            = true
  cloudwatch_log_group_retention_in_days = local.db.cloudwatch_log_group_retention_in_days[each.key]

  backup_retention_period  = local.db.backup_retention_period[each.key]
  delete_automated_backups = local.db.delete_automated_backups
  deletion_protection      = each.value.deletion_protection
  skip_final_snapshot      = each.value.skip_final_snapshot
}
