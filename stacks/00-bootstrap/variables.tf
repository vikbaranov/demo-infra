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

variable "github_owner_id" {
  type        = number
  description = "Numeric ID of github_owner (gh api users/<owner> -q .id)."
}

variable "github_repo_ids" {
  type = object({
    demo-infra           = number
    realworld-backend-go = number
    demo-helm-charts     = number
  })
  description = "Numeric IDs of the repositories trusted by the CI roles (gh api repos/<owner>/<repo> -q .id)."
}

variable "guardduty_enabled" {
  type        = bool
  description = "Create the GuardDuty detector with EKS audit log monitoring. Disable if the account already has one or a policy denies GuardDuty."
}

variable "cloudtrail_enabled" {
  type        = bool
  description = "Create the account trail for management events. Disable if an organization trail already covers the account or a policy denies CloudTrail."
}

variable "cloudtrail_retention_days" {
  type        = number
  description = "Days the trail logs are kept in S3."
}
