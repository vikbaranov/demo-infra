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

variable "cidr" {
  type        = string
  description = "IPv4 CIDR of the VPC; a /16 that does not overlap other environments."

  validation {
    condition     = can(cidrhost(var.cidr, 0)) && endswith(var.cidr, "/16")
    error_message = "cidr must be a valid /16 IPv4 CIDR block."
  }
}

variable "az_count" {
  type        = number
  description = "Number of availability zones to spread subnets over."

  validation {
    condition     = var.az_count >= 2 && var.az_count <= 3
    error_message = "az_count must be 2 or 3."
  }
}

variable "single_nat_gateway" {
  type        = bool
  description = "Use one shared NAT gateway instead of one per availability zone."
}

variable "flow_log_retention_days" {
  type        = number
  description = "Retention of the VPC flow logs, in days."
}
