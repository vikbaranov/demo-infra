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

variable "stack" {
  type        = string
  description = "Stack path, e.g. account/0-bootstrap."

  validation {
    condition     = can(regex("^(account|env|cluster)/[0-9]-[a-z]+$", var.stack))
    error_message = "stack must match ^(account|env|cluster)/[0-9]-[a-z]+$."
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
    demo-infra                    = number
    realworld-backend-go          = number
    demo-helm-charts              = number
    angular-realworld-example-app = number
  })
  description = "Numeric IDs of the repositories trusted by the CI roles (gh api repos/<owner>/<repo> -q .id)."
}

variable "frontend_deploy_environments" {
  type        = list(string)
  default     = ["dev"]
  description = "GitHub environments of the frontend repository that can assume the frontend-deploy role."

  validation {
    condition     = length(var.frontend_deploy_environments) > 0 && alltrue([for e in var.frontend_deploy_environments : can(regex("^[A-Za-z0-9_-]+$", e))])
    error_message = "frontend_deploy_environments must have at least one name. A name has only letters, digits, hyphens and underscores."
  }
}
