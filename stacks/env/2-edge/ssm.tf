locals {
  ssm_prefix = "/infra/${var.env}/${var.region}/edge"

  ssm_values = {
    alb_security_group_id = aws_security_group.alb.id
    api_origin_host       = local.api_origin_host

    "sites/${var.site_name}/domain"           = local.domain
    "sites/${var.site_name}/bucket_name"      = aws_s3_bucket.frontend.id
    "sites/${var.site_name}/distribution_id"  = aws_cloudfront_distribution.this.id
    "sites/${var.site_name}/distribution_arn" = aws_cloudfront_distribution.this.arn

    "backends/${var.backend.name}/target_group_arn" = aws_lb_target_group.backend.arn
    "backends/${var.backend.name}/port"             = tostring(var.backend.port)
  }
}

resource "aws_ssm_parameter" "edge" {
  for_each = local.ssm_values

  name  = "${local.ssm_prefix}/${each.key}"
  type  = "String"
  value = each.value
}
