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
    demo-infra                    = number
    realworld-backend-go          = number
    demo-helm-charts              = number
    angular-realworld-example-app = number
  })
  description = "Numeric IDs of the repositories trusted by the CI roles (gh api repos/<owner>/<repo> -q .id)."
}
