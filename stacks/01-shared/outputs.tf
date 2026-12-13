output "ecr_repository_urls" {
  description = "ECR repository URLs by repository name."
  value       = { for name, r in aws_ecr_repository.this : name => r.repository_url }
}

output "cosign_kms_key_arn" {
  description = "ARN of the cosign signing key."
  value       = aws_kms_key.cosign.arn
}

output "secret_arns" {
  description = "Secrets Manager secret ARNs by secret name."
  value       = { for name, s in aws_secretsmanager_secret.this : name => s.arn }
}

output "alerts_function_arn" {
  description = "ARN of the Lambda function that forwards alarms and events to Telegram."
  value       = aws_lambda_function.alerts.arn
}
