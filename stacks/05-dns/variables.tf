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
  description = "Layer name, e.g. 05-dns."

  validation {
    condition     = can(regex("^[0-9]{2}-[a-z-]+$", var.layer))
    error_message = "layer must match ^[0-9]{2}-[a-z-]+$."
  }
}

variable "zone_name" {
  type        = string
  description = "Fully qualified name of the Route 53 hosted zone, delegated from the parent zone in Cloudflare."

  validation {
    condition     = can(regex("^([a-z0-9]([a-z0-9-]*[a-z0-9])?\\.)+[a-z]{2,}$", var.zone_name))
    error_message = "zone_name must be a lowercase fully qualified domain name without a trailing dot."
  }
}

variable "cloudflare_zone_id" {
  type        = string
  description = "ID of the parent Cloudflare zone that receives the NS delegation records."

  # Fails on the TODO placeholder so a plan cannot run before it is filled in.
  validation {
    condition     = !startswith(var.cloudflare_zone_id, "TODO") && length(var.cloudflare_zone_id) > 0
    error_message = "cloudflare_zone_id must be a real Cloudflare zone ID; replace the TODO placeholder in envs/shared/dns.tfvars."
  }
}

variable "add_amazon_caa" {
  type        = bool
  description = "Create a CAA record in the Route 53 zone that allows Amazon to issue certificates."
  default     = false
}
