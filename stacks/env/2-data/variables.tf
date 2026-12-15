variable "env" {
  type        = string
  description = "Environment."

  validation {
    condition     = contains(["dev", "staging", "prod"], var.env)
    error_message = "env must be one of: dev, staging, prod."
  }
}

variable "region" {
  type        = string
  description = "AWS region."
}

variable "stack" {
  type        = string
  description = "Stack path, e.g. account/0-bootstrap."

  validation {
    condition     = can(regex("^(account|env|cluster)/[0-9]-[a-z]+$", var.stack))
    error_message = "stack must match ^(account|env|cluster)/[0-9]-[a-z]+$."
  }
}

variable "databases" {
  type = map(object({
    db_name                    = string
    postgres_version           = string
    instance_class             = string
    multi_az                   = bool
    allocated_storage          = number
    backup_retention_days      = number
    deletion_protection        = bool
    skip_final_snapshot        = bool
    log_min_duration_statement = number
    log_retention_days         = number
  }))
  description = "Databases by name. Each entry creates one RDS instance."

  validation {
    condition     = alltrue([for k in keys(var.databases) : can(regex("^[a-z][a-z0-9-]*$", k))])
    error_message = "Database names must match ^[a-z][a-z0-9-]*$."
  }

  validation {
    condition     = alltrue([for v in values(var.databases) : can(regex("^[a-z][a-z0-9_]*$", v.db_name))])
    error_message = "db_name must match ^[a-z][a-z0-9_]*$; replace the TODO placeholder."
  }

  validation {
    condition     = alltrue([for v in values(var.databases) : can(regex("^[0-9]+$", v.postgres_version))])
    error_message = "postgres_version must be a major version number, e.g. 18; replace the TODO placeholder."
  }

  validation {
    condition     = alltrue([for v in values(var.databases) : can(regex("^db\\.[a-z0-9]+\\.[a-z0-9]+$", v.instance_class))])
    error_message = "instance_class must look like db.t4g.micro; replace the TODO placeholder."
  }
}

variable "aws_backup_retention_days" {
  type        = number
  description = "Retention of the daily AWS Backup recovery points of all databases, in days."
}
