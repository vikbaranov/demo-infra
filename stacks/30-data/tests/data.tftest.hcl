mock_provider "aws" {
  mock_data "aws_partition" {
    defaults = {
      partition  = "aws"
      dns_suffix = "amazonaws.com"
    }
  }

  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }
}

override_data {
  target = data.aws_ssm_parameter.vpc_id
  values = {
    insecure_value = "vpc-0123456789abcdef0"
  }
}

override_data {
  target = data.aws_ssm_parameter.database_subnet_ids
  values = {
    insecure_value = "[\"subnet-a\",\"subnet-b\"]"
  }
}

override_data {
  target = data.aws_ssm_parameters_by_path.eks
  values = {
    names = [
      "/infra/dev/us-east-1/eks/dev-shared/cluster_name",
      "/infra/dev/us-east-1/eks/dev-shared/node_security_group_id",
      "/infra/dev/us-east-1/eks/dev-extra/node_security_group_id",
      "/infra/dev/us-east-1/eks/dev-extra/cluster_security_group_id",
    ]
    values = [
      "dev-shared",
      "sg-0aaa",
      "sg-0bbb",
      "sg-0ccc",
    ]
  }
}

variables {
  env                         = "dev"
  region                      = "us-east-1"
  layer                       = "30-data"
  db_name                     = "realworld"
  postgres_version            = "18"
  instance_class              = "db.t4g.micro"
  multi_az                    = false
  allocated_storage           = 20
  backup_retention_days       = 7
  deletion_protection         = false
  skip_final_snapshot         = true
  log_min_duration_statement  = 500
  log_retention_days          = 7
  backup_vault_retention_days = 14
  backup_vault_force_destroy  = true
}

run "ingress_per_cluster" {
  command = plan

  assert {
    condition     = length(aws_vpc_security_group_ingress_rule.postgres) == 2
    error_message = "Expected one ingress rule per cluster node security group."
  }

  assert {
    condition = alltrue([
      for r in values(aws_vpc_security_group_ingress_rule.postgres) :
      r.from_port == 5432 && r.to_port == 5432 && r.ip_protocol == "tcp"
    ])
    error_message = "Ingress rules must allow TCP 5432 only."
  }

  assert {
    condition     = toset([for r in values(aws_vpc_security_group_ingress_rule.postgres) : r.referenced_security_group_id]) == toset(["sg-0aaa", "sg-0bbb"])
    error_message = "Ingress must come from the node security groups of both clusters."
  }

  assert {
    condition     = length(aws_security_group.postgres.egress) == 0
    error_message = "The database security group must have no egress rules."
  }
}

run "no_clusters" {
  command = plan

  override_data {
    target = data.aws_ssm_parameters_by_path.eks
    values = {
      names  = []
      values = []
    }
  }

  assert {
    condition     = length(aws_vpc_security_group_ingress_rule.postgres) == 0
    error_message = "Without clusters there must be no ingress rules."
  }
}

run "parameter_group" {
  command = plan

  assert {
    condition     = aws_db_parameter_group.postgres.family == "postgres18"
    error_message = "Parameter group family must follow postgres_version."
  }

  assert {
    condition     = one([for p in aws_db_parameter_group.postgres.parameter : p.value if p.name == "rds.force_ssl"]) == "1"
    error_message = "rds.force_ssl must be 1."
  }

  assert {
    condition     = one([for p in aws_db_parameter_group.postgres.parameter : p.value if p.name == "log_min_duration_statement"]) == "500"
    error_message = "log_min_duration_statement must come from the variable."
  }
}

run "instance_settings" {
  command = plan

  assert {
    condition     = local.db.manage_master_user_password == true
    error_message = "The master password must be managed by RDS."
  }

  assert {
    condition     = local.db.storage_encrypted == true && local.db.publicly_accessible == false
    error_message = "Storage must be encrypted and the instance private."
  }

  assert {
    condition     = jsonencode(local.db.enabled_cloudwatch_logs_exports) == jsonencode(["postgresql", "upgrade"])
    error_message = "Exports must be postgresql and upgrade."
  }

  assert {
    condition     = local.db.cloudwatch_log_group_retention_in_days == 7 && local.db.backup_retention_period == 7
    error_message = "Retention values must come from variables."
  }
}

run "backup" {
  command = plan

  assert {
    condition     = one([for r in aws_backup_plan.db.rule : one(r.lifecycle).delete_after]) == 14
    error_message = "Backup retention must come from backup_vault_retention_days."
  }

  assert {
    condition     = aws_backup_vault.db.force_destroy == true
    error_message = "The backup vault must follow backup_vault_force_destroy."
  }

  assert {
    condition     = endswith(aws_iam_role_policy_attachment.backup.policy_arn, "/service-role/AWSBackupServiceRolePolicyForBackup")
    error_message = "The backup role must use the AWS managed backup policy."
  }
}

run "ssm_parameters" {
  command = plan

  assert {
    condition = toset(keys(aws_ssm_parameter.data)) == toset([
      "db_address", "db_port", "db_name", "db_master_secret_arn", "db_security_group_id",
    ])
    error_message = "Unexpected set of SSM parameters."
  }

  assert {
    condition     = alltrue([for k, p in aws_ssm_parameter.data : p.name == "/infra/dev/us-east-1/data/${k}"])
    error_message = "SSM parameters must live under /infra/dev/us-east-1/data/."
  }
}

run "todo_postgres_version_rejected" {
  command = plan

  variables {
    postgres_version = "TODO_POSTGRES_VERSION"
  }

  expect_failures = [var.postgres_version]
}

run "todo_instance_class_rejected" {
  command = plan

  variables {
    instance_class = "TODO_INSTANCE_CLASS"
  }

  expect_failures = [var.instance_class]
}

run "todo_db_name_rejected" {
  command = plan

  variables {
    db_name = "TODO_DB_NAME"
  }

  expect_failures = [var.db_name]
}
