variable "env" {
  type        = string
  description = "Environment."

  validation {
    condition     = contains(["shared", "dev", "staging", "prod"], var.env)
    error_message = "env must be one of: shared, dev, staging, prod."
  }
}

variable "region" {
  type        = string
  description = "AWS region."
}

variable "layer" {
  type        = string
  description = "Layer name, e.g. 00-bootstrap."

  validation {
    condition     = can(regex("^[0-9]{2}-[a-z-]+$", var.layer))
    error_message = "layer must match ^[0-9]{2}-[a-z-]+$."
  }
}

variable "github_owner" {
  type        = string
  description = "GitHub account or organization that owns the repositories trusted by the CI roles."
}

variable "budget_limit_usd" {
  type        = number
  description = "Monthly cost budget limit in USD."

  validation {
    condition     = var.budget_limit_usd > 0
    error_message = "budget_limit_usd must be greater than 0."
  }
}

variable "budget_notification_email" {
  type        = string
  description = "Email address that receives budget and cost anomaly notifications."

  # Fails on the TODO placeholder so a plan cannot run before it is filled in.
  validation {
    condition     = can(regex("^[^@[:space:]]+@[^@[:space:]]+$", var.budget_notification_email))
    error_message = "budget_notification_email must be a valid email address; replace the TODO placeholder in envs/shared/bootstrap.tfvars."
  }
}

variable "anomaly_threshold_usd" {
  type        = number
  description = "Minimum total impact in USD for a cost anomaly to be reported."
  default     = 10
}
