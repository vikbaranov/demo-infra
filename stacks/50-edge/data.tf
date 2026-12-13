data "aws_caller_identity" "current" {}

# The values below are not secrets, so insecure_value is used to keep them readable.
data "aws_ssm_parameter" "dns" {
  for_each = toset(["zone_id", "zone_name"])

  name = "/infra/shared/${var.region}/dns/${each.key}"
}

data "aws_ssm_parameter" "frontend_deploy_role_name" {
  name = "/infra/shared/${var.region}/bootstrap/frontend_deploy_role_name"
}

data "aws_cloudfront_cache_policy" "caching_optimized" {
  name = "Managed-CachingOptimized"
}

data "aws_cloudfront_cache_policy" "caching_disabled" {
  name = "Managed-CachingDisabled"
}

data "aws_cloudfront_origin_request_policy" "all_viewer_except_host" {
  name = "Managed-AllViewerExceptHostHeader"
}

data "aws_cloudfront_response_headers_policy" "security_headers" {
  name = "Managed-SecurityHeadersPolicy"
}

locals {
  account_id = data.aws_caller_identity.current.account_id
  zone_id    = data.aws_ssm_parameter.dns["zone_id"].insecure_value
  zone_name  = trimsuffix(data.aws_ssm_parameter.dns["zone_name"].insecure_value, ".")

  domain          = "${var.env}.${local.zone_name}"
  api_origin_host = "api-origin.${local.domain}"
}
