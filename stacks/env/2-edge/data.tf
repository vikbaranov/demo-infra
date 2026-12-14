data "aws_caller_identity" "current" {}

# The values below are not secrets, so insecure_value is used to keep them readable.
data "aws_ssm_parameter" "frontend_deploy_role_name" {
  name = "/infra/shared/${var.region}/bootstrap/frontend_deploy_role_name"
}

data "aws_ssm_parameter" "vpc_id" {
  name = "/infra/${var.env}/${var.region}/network/vpc_id"
}

data "aws_ssm_parameter" "vpc_cidr" {
  name = "/infra/${var.env}/${var.region}/network/vpc_cidr"
}

data "aws_ssm_parameter" "public_subnet_ids" {
  name = "/infra/${var.env}/${var.region}/network/public_subnet_ids"
}

data "aws_ec2_managed_prefix_list" "cloudfront" {
  name = "com.amazonaws.global.cloudfront.origin-facing"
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

  domain            = aws_cloudfront_distribution.this.domain_name
  api_origin_host   = aws_lb.api.dns_name
  vpc_id            = data.aws_ssm_parameter.vpc_id.insecure_value
  vpc_cidr          = data.aws_ssm_parameter.vpc_cidr.insecure_value
  public_subnet_ids = jsondecode(data.aws_ssm_parameter.public_subnet_ids.insecure_value)
}
