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
  description = "Layer name, e.g. 20-eks."

  validation {
    condition     = can(regex("^[0-9]{2}-[a-z-]+$", var.layer))
    error_message = "layer must match ^[0-9]{2}-[a-z-]+$."
  }
}

variable "cluster_name" {
  type        = string
  description = "EKS cluster name."
}

variable "kubernetes_version" {
  type        = string
  description = "Kubernetes minor version of the control plane, e.g. 1.34. Use the latest version in EKS standard support."

  validation {
    condition     = can(regex("^1\\.[0-9]+$", var.kubernetes_version))
    error_message = "kubernetes_version must look like 1.NN; replace the TODO placeholder with a real version."
  }
}

variable "addon_versions" {
  type = object({
    coredns                = string
    kube_proxy             = string
    vpc_cni                = string
    eks_pod_identity_agent = string
    aws_ebs_csi_driver     = string
  })
  description = "EKS add-on versions compatible with kubernetes_version. scripts/eks-addon-versions.sh prints them."

  validation {
    condition     = alltrue([for v in values(var.addon_versions) : !startswith(v, "TODO")])
    error_message = "addon_versions must not contain TODO placeholders; run scripts/eks-addon-versions.sh <kubernetes_version>."
  }
}

variable "cluster_admin_arns" {
  type        = list(string)
  description = "IAM user or role ARNs with cluster admin access and KMS key administration."

  validation {
    condition     = length(var.cluster_admin_arns) > 0
    error_message = "cluster_admin_arns must not be empty."
  }

  validation {
    condition     = alltrue([for a in var.cluster_admin_arns : can(regex("^arn:aws[a-z-]*:iam::[0-9]{12}:(user|role)/[A-Za-z0-9+=,.@_/-]+$", a))])
    error_message = "Every cluster_admin_arns entry must be an IAM user or role ARN."
  }
}

variable "admin_cidrs" {
  type        = list(string)
  description = "CIDR blocks allowed to reach the public Kubernetes API endpoint."

  validation {
    condition     = length(var.admin_cidrs) > 0
    error_message = "admin_cidrs must not be empty."
  }

  validation {
    condition     = alltrue([for c in var.admin_cidrs : can(cidrhost(c, 0))])
    error_message = "Every admin_cidrs entry must be a valid CIDR block; replace TODO placeholders."
  }

  validation {
    condition     = alltrue([for c in var.admin_cidrs : !endswith(c, "/0")])
    error_message = "admin_cidrs must not open the endpoint to everyone (/0)."
  }
}

variable "system_node_group" {
  type = object({
    instance_types = list(string)
    min_size       = number
    max_size       = number
    desired_size   = number
  })
  description = "Managed node group that runs cluster-critical workloads."

  # The account's EC2 policy denies RunInstances for any other type.
  validation {
    condition     = alltrue([for t in var.system_node_group.instance_types : can(regex("^t(2|3|3a)\\.(nano|micro|small|medium)$", t))])
    error_message = "instance_types must be t2, t3 or t3a, size nano to medium."
  }
}

variable "control_plane_log_retention_days" {
  type        = number
  description = "Retention of the control plane CloudWatch log group, in days."
}

variable "container_log_retention_days" {
  type        = number
  description = "Retention of the pod log group written by Fluent Bit, in days."
}
