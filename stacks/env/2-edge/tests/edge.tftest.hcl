mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "123456789012"
    }
  }
}

override_data {
  target = data.aws_lb.api
  values = {
    dns_name = "dev-shared-backend-123.us-east-1.elb.amazonaws.com"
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
  stack                              = "env/2-edge"
  price_class                        = "PriceClass_100"
  noncurrent_version_expiration_days = 30
  api_origin_alb_name                = "dev-shared-backend"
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
    condition     = aws_cloudfront_distribution.this.aliases == null && aws_cloudfront_distribution.this.viewer_certificate[0].cloudfront_default_certificate
    error_message = "Use the CloudFront domain and certificate."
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
      ]).domain_name == "dev-shared-backend-123.us-east-1.elb.amazonaws.com" && one([
      for o in aws_cloudfront_distribution.this.origin : o if o.origin_id == "api"
    ]).custom_origin_config[0].origin_protocol_policy == "http-only"
    error_message = "Use the ALB over HTTP as the API origin."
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
