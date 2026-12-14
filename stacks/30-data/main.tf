locals {
  # Node security group of every cluster that exported one, keyed by cluster name.
  node_security_group_ids = {
    for i, name in nonsensitive(data.aws_ssm_parameters_by_path.eks.names) :
    split("/", name)[5] => nonsensitive(data.aws_ssm_parameters_by_path.eks.values)[i]
    if endswith(name, "/node_security_group_id")
  }

  # Instance-level module arguments, grouped so the tests can read them.
  db = {
    manage_master_user_password = true
    storage_encrypted           = true
    publicly_accessible         = false

    enabled_cloudwatch_logs_exports        = ["postgresql", "upgrade"]
    cloudwatch_log_group_retention_in_days = var.log_retention_days
    backup_retention_period                = var.backup_retention_days
  }

  # AWS returns pending-reboot for rds.force_ssl. Another apply_method shows a change in each plan.
  parameters = {
    "rds.force_ssl" = {
      value        = "1"
      apply_method = "pending-reboot"
    }
    log_min_duration_statement = {
      value        = tostring(var.log_min_duration_statement)
      apply_method = "immediate"
    }
  }
}

resource "aws_security_group" "postgres" {
  name_prefix = "${var.env}-postgres-"
  description = "PostgreSQL access from EKS nodes"
  vpc_id      = data.aws_ssm_parameter.vpc_id.insecure_value
  egress      = []

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_vpc_security_group_ingress_rule" "postgres" {
  for_each = local.node_security_group_ids

  security_group_id            = aws_security_group.postgres.id
  description                  = "PostgreSQL from nodes of ${each.key}"
  referenced_security_group_id = each.value
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
}

resource "aws_db_parameter_group" "postgres" {
  name_prefix = "${var.env}-postgres-"
  family      = "postgres${var.postgres_version}"

  dynamic "parameter" {
    for_each = local.parameters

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

  identifier = "${var.env}-postgres"

  engine            = "postgres"
  engine_version    = var.postgres_version
  instance_class    = var.instance_class
  storage_type      = "gp3"
  allocated_storage = var.allocated_storage
  multi_az          = var.multi_az

  db_name = var.db_name
  port    = 5432

  username                    = "realworld_admin"
  manage_master_user_password = local.db.manage_master_user_password
  storage_encrypted           = local.db.storage_encrypted
  publicly_accessible         = local.db.publicly_accessible

  create_db_subnet_group = true
  subnet_ids             = jsondecode(data.aws_ssm_parameter.database_subnet_ids.insecure_value)
  vpc_security_group_ids = [aws_security_group.postgres.id]

  create_db_parameter_group = false
  parameter_group_name      = aws_db_parameter_group.postgres.name

  enabled_cloudwatch_logs_exports        = local.db.enabled_cloudwatch_logs_exports
  create_cloudwatch_log_group            = true
  cloudwatch_log_group_retention_in_days = local.db.cloudwatch_log_group_retention_in_days

  backup_retention_period = local.db.backup_retention_period
  deletion_protection     = var.deletion_protection
  skip_final_snapshot     = var.skip_final_snapshot
}
