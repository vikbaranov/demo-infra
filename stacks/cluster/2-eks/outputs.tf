output "cluster_name" {
  description = "Name of the EKS cluster."
  value       = module.eks.cluster_name
}

output "cluster_endpoint" {
  description = "Kubernetes API endpoint."
  value       = module.eks.cluster_endpoint
}

output "cluster_certificate_authority_data" {
  description = "Base64-encoded certificate authority data of the cluster."
  value       = module.eks.cluster_certificate_authority_data
}

output "cluster_security_group_id" {
  description = "ID of the cluster security group."
  value       = module.eks.cluster_security_group_id
}

output "node_security_group_id" {
  description = "ID of the shared node security group."
  value       = module.eks.node_security_group_id
}

output "node_iam_role_arn" {
  description = "ARN of the IAM role of the system node group."
  value       = module.eks.eks_managed_node_groups["system"].iam_role_arn
}

output "kms_key_arn" {
  description = "ARN of the CMK that encrypts Kubernetes secrets."
  value       = module.eks.kms_key_arn
}

output "karpenter_node_role_name" {
  description = "Name of the IAM role of nodes launched by Karpenter."
  value       = module.karpenter.node_iam_role_name
}

output "karpenter_interruption_queue_name" {
  description = "Name of the SQS queue with spot interruption events."
  value       = module.karpenter.queue_name
}
