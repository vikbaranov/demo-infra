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

variable "noncurrent_version_expiration_days" {
  type        = number
  description = "Days after which noncurrent versions of frontend objects are deleted."
}

variable "api_origin_alb_name" {
  type        = string
  description = "Name of the backend ALB. The API origin uses its DNS name."
}

variable "force_destroy" {
  type        = bool
  description = "Delete the frontend bucket together with its objects on destroy."
}
