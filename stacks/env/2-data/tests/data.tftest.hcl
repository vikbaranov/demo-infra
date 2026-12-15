mock_provider "aws" {}

override_data {
  target = data.aws_partition.current
  values = {
    partition = "aws"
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

variables {
  env    = "dev"
  region = "us-east-1"
  stack  = "env/2-data"

  aws_backup_retention_days = 35

  databases = {
    realworld = {
      db_name                    = "realworld"
      postgres_version           = "18"
      instance_class             = "db.t4g.micro"
      multi_az                   = false
      allocated_storage          = 20
      backup_retention_days      = 7
      deletion_protection        = false
      skip_final_snapshot        = true
      log_min_duration_statement = 500
      log_retention_days         = 7
    }
  }
}

run "no_cluster_ingress" {
  command = plan

  assert {
    condition     = length(aws_security_group.postgres) == 1
    error_message = "Expected one security group per database."
  }

  assert {
    condition     = length(aws_security_group.postgres["realworld"].egress) == 0
    error_message = "The database security group must have no egress rules."
  }

  assert {
    condition     = aws_security_group.postgres["realworld"].description == "PostgreSQL access from the clusters of the environment"
    error_message = "Unexpected security group description."
  }
}

run "identifier" {
  command = plan

  assert {
    condition     = module.db["realworld"].db_instance_identifier == "dev-realworld"
    error_message = "The identifier must be <env>-<db>."
  }
}

run "parameter_group" {
  command = plan

  assert {
    condition     = aws_db_parameter_group.postgres["realworld"].family == "postgres18"
    error_message = "Parameter group family must follow postgres_version."
  }

  assert {
    condition     = one([for p in aws_db_parameter_group.postgres["realworld"].parameter : p.value if p.name == "rds.force_ssl"]) == "1"
    error_message = "rds.force_ssl must be 1."
  }

  assert {
    condition     = one([for p in aws_db_parameter_group.postgres["realworld"].parameter : p.value if p.name == "log_min_duration_statement"]) == "500"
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
    condition     = local.db.cloudwatch_log_group_retention_in_days["realworld"] == 7 && local.db.backup_retention_period["realworld"] == 7
    error_message = "Retention values must come from variables."
  }
}

run "ssm_parameters" {
  command = plan

  assert {
    condition = toset(keys(aws_ssm_parameter.data)) == toset([
      "realworld/db_address", "realworld/db_port", "realworld/db_name",
      "realworld/db_master_secret_arn", "realworld/db_security_group_id",
    ])
    error_message = "Unexpected set of SSM parameters."
  }

  assert {
    condition     = alltrue([for k, p in aws_ssm_parameter.data : p.name == "/infra/dev/us-east-1/data/${k}"])
    error_message = "SSM parameters must live under /infra/dev/us-east-1/data/<db>/."
  }
}
run "two_databases" {
  command = plan

  variables {
    databases = {
      realworld = {
        db_name                    = "realworld"
        postgres_version           = "18"
        instance_class             = "db.t4g.micro"
        multi_az                   = false
        allocated_storage          = 20
        backup_retention_days      = 7
        deletion_protection        = false
        skip_final_snapshot        = true
        log_min_duration_statement = 500
        log_retention_days         = 7
      }
      audit = {
        db_name                    = "audit"
        postgres_version           = "18"
        instance_class             = "db.t4g.micro"
        multi_az                   = false
        allocated_storage          = 20
        backup_retention_days      = 7
        deletion_protection        = false
        skip_final_snapshot        = true
        log_min_duration_statement = 500
        log_retention_days         = 7
      }
    }
  }

  assert {
    condition     = length(aws_security_group.postgres) == 2
    error_message = "Expected one security group per database."
  }

  assert {
    condition     = length(aws_ssm_parameter.data) == 10
    error_message = "Expected five SSM parameters per database."
  }
}

run "bad_key_rejected" {
  command = plan

  variables {
    databases = {
      Bad_Name = {
        db_name                    = "realworld"
        postgres_version           = "18"
        instance_class             = "db.t4g.micro"
        multi_az                   = false
        allocated_storage          = 20
        backup_retention_days      = 7
        deletion_protection        = false
        skip_final_snapshot        = true
        log_min_duration_statement = 500
        log_retention_days         = 7
      }
    }
  }

  expect_failures = [var.databases]
}

run "todo_postgres_version_rejected" {
  command = plan

  variables {
    databases = {
      realworld = {
        db_name                    = "realworld"
        postgres_version           = "TODO_POSTGRES_VERSION"
        instance_class             = "db.t4g.micro"
        multi_az                   = false
        allocated_storage          = 20
        backup_retention_days      = 7
        deletion_protection        = false
        skip_final_snapshot        = true
        log_min_duration_statement = 500
        log_retention_days         = 7
      }
    }
  }

  expect_failures = [var.databases]
}

run "todo_instance_class_rejected" {
  command = plan

  variables {
    databases = {
      realworld = {
        db_name                    = "realworld"
        postgres_version           = "18"
        instance_class             = "TODO_INSTANCE_CLASS"
        multi_az                   = false
        allocated_storage          = 20
        backup_retention_days      = 7
        deletion_protection        = false
        skip_final_snapshot        = true
        log_min_duration_statement = 500
        log_retention_days         = 7
      }
    }
  }

  expect_failures = [var.databases]
}

run "todo_db_name_rejected" {
  command = plan

  variables {
    databases = {
      realworld = {
        db_name                    = "TODO_DB_NAME"
        postgres_version           = "18"
        instance_class             = "db.t4g.micro"
        multi_az                   = false
        allocated_storage          = 20
        backup_retention_days      = 7
        deletion_protection        = false
        skip_final_snapshot        = true
        log_min_duration_statement = 500
        log_retention_days         = 7
      }
    }
  }

  expect_failures = [var.databases]
}

run "aws_backup" {
  command = plan

  assert {
    condition = one([
      for r in aws_backup_plan.this.rule : r
      if r.schedule == "cron(0 3 * * ? *)" && r.lifecycle[0].delete_after == 35 && r.target_vault_name == "dev-data"
    ]) != null
    error_message = "The backup plan must run daily and keep the recovery points for aws_backup_retention_days."
  }

  assert {
    condition     = length(aws_backup_selection.this.resources) == length(var.databases)
    error_message = "The backup selection must contain each database."
  }
}
