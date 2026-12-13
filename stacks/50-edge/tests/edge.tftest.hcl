mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "123456789012"
    }
  }
}

mock_provider "random" {}

override_data {
  target = data.aws_ssm_parameter.dns["zone_id"]
  values = {
    insecure_value = "Z0123456789ABCDEFGHIJ"
  }
}

override_data {
  target = data.aws_ssm_parameter.dns["zone_name"]
  values = {
    insecure_value = "aws.example.com"
  }
}

override_data {
  target = data.aws_ssm_parameter.frontend_deploy_role_name
  values = {
    insecure_value = "frontend-deploy"
  }
}

override_data {
  target = data.aws_cloudfront_response_headers_policy.security_headers
  values = {
    id = "security-headers-id"
  }
}

# Known at plan time so the policies built from these ARNs can be decoded.
override_resource {
  target          = aws_s3_bucket.frontend
  override_during = plan
  values = {
    id  = "frontend-dev-us-east-1-123456789012"
    arn = "arn:aws:s3:::frontend-dev-us-east-1-123456789012"
  }
}

override_resource {
  target          = aws_cloudfront_distribution.this
  override_during = plan
  values = {
    id  = "E123EXAMPLE"
    arn = "arn:aws:cloudfront::123456789012:distribution/E123EXAMPLE"
  }
}

variables {
  env                                = "dev"
  region                             = "us-east-1"
  layer                              = "50-edge"
  price_class                        = "PriceClass_100"
  waf_rate_limit                     = 1000
  noncurrent_version_expiration_days = 30
  force_destroy                      = true
}

run "bucket" {
  command = plan

  assert {
    condition = (
      aws_s3_bucket_public_access_block.frontend.block_public_acls &&
      aws_s3_bucket_public_access_block.frontend.block_public_policy &&
      aws_s3_bucket_public_access_block.frontend.ignore_public_acls &&
      aws_s3_bucket_public_access_block.frontend.restrict_public_buckets
    )
    error_message = "The bucket must block all public access."
  }

  assert {
    condition     = aws_s3_bucket_ownership_controls.frontend.rule[0].object_ownership == "BucketOwnerEnforced"
    error_message = "Object ownership must be BucketOwnerEnforced."
  }

  assert {
    condition     = one(aws_s3_bucket_server_side_encryption_configuration.frontend.rule).apply_server_side_encryption_by_default[0].sse_algorithm == "AES256"
    error_message = "The bucket must use SSE-S3."
  }

  assert {
    condition     = aws_s3_bucket_versioning.frontend.versioning_configuration[0].status == "Enabled"
    error_message = "Versioning must be enabled."
  }

  assert {
    condition     = aws_s3_bucket_lifecycle_configuration.frontend.rule[0].noncurrent_version_expiration[0].noncurrent_days == 30
    error_message = "Noncurrent versions must expire after 30 days."
  }

  assert {
    condition = (
      jsondecode(aws_s3_bucket_policy.frontend.policy).Statement[0].Principal.Service == "cloudfront.amazonaws.com" &&
      jsondecode(aws_s3_bucket_policy.frontend.policy).Statement[0].Action == "s3:GetObject" &&
      jsondecode(aws_s3_bucket_policy.frontend.policy).Statement[0].Condition.StringEquals["AWS:SourceArn"] == "arn:aws:cloudfront::123456789012:distribution/E123EXAMPLE"
    )
    error_message = "The bucket policy must allow only GetObject from this distribution."
  }
}

run "distribution" {
  command = plan

  assert {
    condition     = aws_cloudfront_distribution.this.aliases == toset(["dev.aws.example.com"])
    error_message = "The alias must be <env>.<zone>."
  }

  assert {
    condition     = length(aws_cloudfront_distribution.this.custom_error_response) == 0
    error_message = "Custom error responses must not be used."
  }

  assert {
    condition = (
      aws_cloudfront_distribution.this.default_cache_behavior[0].target_origin_id == "s3-frontend" &&
      aws_cloudfront_distribution.this.default_cache_behavior[0].response_headers_policy_id == "security-headers-id" &&
      aws_cloudfront_distribution.this.default_cache_behavior[0].viewer_protocol_policy == "redirect-to-https" &&
      one(aws_cloudfront_distribution.this.default_cache_behavior[0].function_association).event_type == "viewer-request"
    )
    error_message = "The default behavior must serve S3 over HTTPS with security headers and the SPA function."
  }

  assert {
    condition = (
      aws_cloudfront_distribution.this.ordered_cache_behavior[0].path_pattern == "/api/*" &&
      aws_cloudfront_distribution.this.ordered_cache_behavior[0].target_origin_id == "api" &&
      length(aws_cloudfront_distribution.this.ordered_cache_behavior[0].allowed_methods) == 7
    )
    error_message = "/api/* must go to the API origin with every method."
  }

  assert {
    condition = one([
      for o in aws_cloudfront_distribution.this.origin : o if o.origin_id == "api"
      ]).domain_name == "api-origin.dev.aws.example.com" && one([
      for o in aws_cloudfront_distribution.this.origin : o if o.origin_id == "api"
    ]).custom_origin_config[0].origin_protocol_policy == "https-only"
    error_message = "The API origin must be api-origin.<domain> over HTTPS."
  }

  assert {
    condition = one(one([
      for o in aws_cloudfront_distribution.this.origin : o if o.origin_id == "api"
    ]).custom_header).name == "X-Origin-Verify"
    error_message = "The API origin must send the verification header."
  }

  # The policy IDs are lookup arguments that mocks cannot fill, so the lookups are checked by name.
  assert {
    condition = (
      data.aws_cloudfront_cache_policy.caching_optimized.name == "Managed-CachingOptimized" &&
      data.aws_cloudfront_cache_policy.caching_disabled.name == "Managed-CachingDisabled" &&
      data.aws_cloudfront_origin_request_policy.all_viewer_except_host.name == "Managed-AllViewerExceptHostHeader"
    )
    error_message = "Behaviors must use the managed CachingOptimized, CachingDisabled and AllViewerExceptHostHeader policies."
  }

  assert {
    condition     = aws_cloudfront_distribution.this.viewer_certificate[0].minimum_protocol_version == "TLSv1.2_2021"
    error_message = "Viewer TLS must be at least TLSv1.2_2021."
  }
}

run "spa_function" {
  command = plan

  assert {
    condition     = strcontains(aws_cloudfront_function.spa_fallback.code, "/\\.(js|css|ico|svg|png|jpg|webp|woff|woff2|txt|json|map|webmanifest)$/i")
    error_message = "The SPA function must match the extension list, not any dot in the path."
  }

  assert {
    condition     = aws_cloudfront_function.spa_fallback.runtime == "cloudfront-js-2.0" && aws_cloudfront_function.spa_fallback.publish
    error_message = "The SPA function must be published on cloudfront-js-2.0."
  }
}

run "certificates" {
  command = plan

  assert {
    condition     = aws_acm_certificate.this["cloudfront"].domain_name == "dev.aws.example.com" && aws_acm_certificate.this["alb"].domain_name == "*.dev.aws.example.com"
    error_message = "Certificates must cover <domain> for CloudFront and *.<domain> for the ALB."
  }

  assert {
    condition     = alltrue([for c in aws_acm_certificate.this : c.validation_method == "DNS"])
    error_message = "Certificates must be validated through DNS."
  }

  assert {
    condition     = alltrue([for r in aws_route53_record.certificate_validation : r.zone_id == "Z0123456789ABCDEFGHIJ"])
    error_message = "Validation records must live in the zone from 05-dns."
  }
}

run "waf" {
  command = plan

  assert {
    condition     = aws_wafv2_web_acl.this.scope == "CLOUDFRONT"
    error_message = "The web ACL must have the CLOUDFRONT scope."
  }

  assert {
    condition = toset([
      for r in aws_wafv2_web_acl.this.rule : r.statement[0].managed_rule_group_statement[0].name
      if length(r.statement[0].managed_rule_group_statement) > 0
      ]) == toset([
      "AWSManagedRulesCommonRuleSet", "AWSManagedRulesKnownBadInputsRuleSet", "AWSManagedRulesAmazonIpReputationList",
    ])
    error_message = "Unexpected set of managed rule groups."
  }

  assert {
    condition = one([
      for r in aws_wafv2_web_acl.this.rule : r.statement[0].rate_based_statement[0].limit
      if length(r.statement[0].rate_based_statement) > 0
    ]) == 1000
    error_message = "The rate limit must come from the variable."
  }
}

run "frontend_deploy" {
  command = plan

  assert {
    condition     = aws_iam_role_policy.frontend_deploy.role == "frontend-deploy"
    error_message = "The policy must be attached to the frontend-deploy role from 00-bootstrap."
  }

  assert {
    condition = (
      jsondecode(aws_iam_role_policy.frontend_deploy.policy).Statement[1].Resource == ["arn:aws:s3:::frontend-dev-us-east-1-123456789012/*"] &&
      jsondecode(aws_iam_role_policy.frontend_deploy.policy).Statement[2].Resource == ["arn:aws:cloudfront::123456789012:distribution/E123EXAMPLE"]
    )
    error_message = "frontend-deploy must be limited to this bucket and distribution."
  }

  assert {
    condition = !anytrue([
      for s in jsondecode(aws_iam_role_policy.frontend_deploy.policy).Statement : contains(s.Action, "s3:DeleteObject")
    ])
    error_message = "frontend-deploy must not delete objects."
  }
}

run "ssm_parameters" {
  command = plan

  assert {
    condition = toset(keys(aws_ssm_parameter.edge)) == toset([
      "domain", "api_origin_host", "bucket_name", "distribution_id", "distribution_arn",
      "alb_certificate_arn", "origin_verify_header_name", "origin_verify_secret_arn",
    ])
    error_message = "Unexpected set of SSM parameters."
  }

  assert {
    condition     = alltrue([for k, p in aws_ssm_parameter.edge : p.name == "/infra/dev/us-east-1/edge/${k}"])
    error_message = "SSM parameters must live under /infra/dev/us-east-1/edge/."
  }

  assert {
    condition     = aws_ssm_parameter.edge["distribution_id"].value == "E123EXAMPLE"
    error_message = "The distribution ID must be exported."
  }
}

run "other_region_rejected" {
  command = plan

  variables {
    region = "eu-west-1"
  }

  expect_failures = [var.region]
}
