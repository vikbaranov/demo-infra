output "pod_identity_role_arns" {
  description = "IAM role ARNs of the add-on Pod Identity associations, keyed by add-on."
  value       = { for k, m in module.pod_identity : k => m.iam_role_arn }
}
