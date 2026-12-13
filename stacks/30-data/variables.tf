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

variable "layer" {
  type        = string
  description = "Layer name, e.g. 30-data."

  validation {
    condition     = can(regex("^[0-9]{2}-[a-z-]+$", var.layer))
    error_message = "layer must match ^[0-9]{2}-[a-z-]+$."
  }
}

variable "db_name" {
  type        = string
  description = "Name of the initial database."

  validation {
    condition     = can(regex("^[a-z][a-z0-9_]*$", var.db_name))
    error_message = "db_name must match ^[a-z][a-z0-9_]*$; replace the TODO placeholder."
  }
}

variable "postgres_version" {
  type        = string
  description = "PostgreSQL major version, e.g. 18. Use the latest major version supported by RDS."

  validation {
    condition     = can(regex("^[0-9]+$", var.postgres_version))
    error_message = "postgres_version must be a major version number; replace the TODO placeholder."
  }
}

variable "instance_class" {
  type        = string
  description = "RDS instance class."

  validation {
    condition     = can(regex("^db\\.[a-z0-9]+\\.[a-z0-9]+$", var.instance_class))
    error_message = "instance_class must look like db.t4g.micro; replace the TODO placeholder."
  }
}

variable "multi_az" {
  type        = bool
  description = "Run a standby in a second availability zone."
}

variable "allocated_storage" {
  type        = number
  description = "Allocated gp3 storage in GiB."
}

variable "backup_retention_days" {
  type        = number
  description = "Retention of RDS automated backups, in days."
}

variable "deletion_protection" {
  type        = bool
  description = "Protect the instance from deletion."
}

variable "skip_final_snapshot" {
  type        = bool
  description = "Skip the final snapshot when the instance is deleted."
}

variable "log_min_duration_statement" {
  type        = number
  description = "Statements running longer than this many milliseconds are logged."
}

variable "log_retention_days" {
  type        = number
  description = "Retention of the PostgreSQL CloudWatch log groups, in days."
}

variable "restore_check_image" {
  type        = string
  description = "PostgreSQL client image of the restore check task, pinned by digest."

  validation {
    condition     = can(regex("@sha256:[0-9a-f]{64}$", var.restore_check_image))
    error_message = "restore_check_image must be pinned by digest."
  }
}
