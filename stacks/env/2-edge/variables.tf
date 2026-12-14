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

variable "price_class" {
  type        = string
  description = "CloudFront price class."

  validation {
    condition     = contains(["PriceClass_100", "PriceClass_200", "PriceClass_All"], var.price_class)
    error_message = "price_class must be PriceClass_100, PriceClass_200 or PriceClass_All."
  }
}

variable "noncurrent_version_expiration_days" {
  type        = number
  description = "Days after which noncurrent versions of frontend objects are deleted."
}

variable "site_name" {
  type        = string
  description = "Name of the site. It appears in resource names and in the SSM parameters of the site."

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]*$", var.site_name))
    error_message = "site_name must match ^[a-z][a-z0-9-]*$."
  }
}

variable "backend" {
  type = object({
    name              = string
    port              = number
    health_check_path = string
  })
  description = "Service behind the load balancer: name, container port and health check path."
}

variable "force_destroy" {
  type        = bool
  description = "Delete the frontend bucket together with its objects on destroy."
}
