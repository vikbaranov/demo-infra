locals {
  ssm_prefix = "/infra/${var.env}/${var.region}/edge"

  ssm_values = {
    domain           = local.domain
    api_origin_host  = local.api_origin_host
    bucket_name      = aws_s3_bucket.frontend.id
    distribution_id  = aws_cloudfront_distribution.this.id
    distribution_arn = aws_cloudfront_distribution.this.arn
  }
}

resource "aws_ssm_parameter" "edge" {
  for_each = local.ssm_values

  name  = "${local.ssm_prefix}/${each.key}"
  type  = "String"
  value = each.value
}
