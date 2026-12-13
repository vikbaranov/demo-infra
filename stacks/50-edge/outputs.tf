output "domain" {
  description = "Public domain served by the distribution."
  value       = local.domain
}

output "bucket_name" {
  description = "Name of the frontend bucket."
  value       = aws_s3_bucket.frontend.id
}

output "distribution_id" {
  description = "ID of the CloudFront distribution."
  value       = aws_cloudfront_distribution.this.id
}

output "distribution_domain_name" {
  description = "CloudFront domain name of the distribution."
  value       = aws_cloudfront_distribution.this.domain_name
}

output "alb_certificate_arn" {
  description = "ARN of the wildcard certificate for the backend ALB."
  value       = aws_acm_certificate_validation.this["alb"].certificate_arn
}

output "origin_verify_secret_arn" {
  description = "ARN of the secret with the origin verification header."
  value       = aws_secretsmanager_secret.origin_verify.arn
}
