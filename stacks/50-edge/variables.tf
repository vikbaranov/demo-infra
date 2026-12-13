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
  description = "AWS region. CloudFront accepts ACM certificates and WAF web ACLs only from us-east-1."

  validation {
    condition     = var.region == "us-east-1"
    error_message = "50-edge must run in us-east-1: CloudFront certificates and web ACLs live only there."
  }
}

variable "layer" {
  type        = string
  description = "Layer name, e.g. 50-edge."

  validation {
    condition     = can(regex("^[0-9]{2}-[a-z-]+$", var.layer))
    error_message = "layer must match ^[0-9]{2}-[a-z-]+$."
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

variable "waf_rate_limit" {
  type        = number
  description = "Requests per client IP in a 5-minute window before WAF blocks it."

  validation {
    condition     = var.waf_rate_limit >= 10
    error_message = "waf_rate_limit must be at least 10."
  }
}

variable "noncurrent_version_expiration_days" {
  type        = number
  description = "Days after which noncurrent versions of frontend objects are deleted."
}

variable "force_destroy" {
  type        = bool
  description = "Delete the frontend bucket together with its objects on destroy."
}
