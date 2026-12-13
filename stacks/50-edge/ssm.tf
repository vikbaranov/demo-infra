locals {
  ssm_prefix = "/infra/${var.env}/${var.region}/edge"

  ssm_values = {
    domain                    = local.domain
    api_origin_host           = local.api_origin_host
    bucket_name               = aws_s3_bucket.frontend.id
    distribution_id           = aws_cloudfront_distribution.this.id
    distribution_arn          = aws_cloudfront_distribution.this.arn
    alb_certificate_arn       = aws_acm_certificate_validation.this["alb"].certificate_arn
    origin_verify_header_name = local.origin_verify_header
    origin_verify_secret_arn  = aws_secretsmanager_secret.origin_verify.arn
  }
}

resource "aws_ssm_parameter" "edge" {
  for_each = local.ssm_values

  name  = "${local.ssm_prefix}/${each.key}"
  type  = "String"
  value = each.value
}
