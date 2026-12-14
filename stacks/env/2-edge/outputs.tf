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
