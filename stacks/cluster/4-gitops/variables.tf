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

variable "cluster_name" {
  type        = string
  description = "EKS cluster name."
}

variable "argocd_chart_version" {
  type        = string
  description = "argo-cd chart version installed at bootstrap; must equal the argocd version of the cluster's stack in the GitOps repository."

  validation {
    condition     = can(regex("^[0-9]+\\.[0-9]+\\.[0-9]+$", var.argocd_chart_version))
    error_message = "argocd_chart_version must be an exact chart version such as 1.2.3."
  }
}

variable "gitops_repo_url" {
  type        = string
  description = "HTTPS URL of the GitOps repository, exactly as the repoURL in its bootstrap manifests."

  validation {
    condition     = can(regex("^https://github\\.com/[^/]+/[^/]+\\.git$", var.gitops_repo_url))
    error_message = "gitops_repo_url must look like https://github.com/<owner>/<repo>.git."
  }
}

variable "github_app_key_revision" {
  type        = number
  description = "Revision of the GitHub App credentials written to the repository secret; increase it to push a rotated key."
  default     = 1
}
