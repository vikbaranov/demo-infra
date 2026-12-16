mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "123456789012"
    }
  }

  mock_resource "aws_lb_target_group" {
    defaults = {
      arn = "arn:aws:elasticloadbalancing:us-east-1:123456789012:targetgroup/dev-backend/0123456789abcdef"
    }
  }
}

override_data {
  target = data.aws_ssm_parameter.vpc_id
  values = {
    insecure_value = "vpc-0123456789abcdef0"
  }
}

override_data {
  target = data.aws_ssm_parameter.vpc_cidr
  values = {
    insecure_value = "10.0.0.0/16"
  }
}

override_data {
  target = data.aws_ssm_parameter.public_subnet_ids
  values = {
    insecure_value = "[\"subnet-a\",\"subnet-b\"]"
  }
}

override_data {
  target = data.aws_ec2_managed_prefix_list.cloudfront
  values = {
    id = "pl-3b927c52"
  }
}

override_resource {
  target          = aws_lb.api
  override_during = plan
  values = {
    arn      = "arn:aws:elasticloadbalancing:us-east-1:123456789012:loadbalancer/app/dev-api/0123456789abcdef"
    dns_name = "dev-api-123.us-east-1.elb.amazonaws.com"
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
    id  = "web-dev-us-east-1-123456789012"
    arn = "arn:aws:s3:::web-dev-us-east-1-123456789012"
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
  site_name                          = "web"
  backend = {
    name              = "backend"
    port              = 8080
    health_check_path = "/healthz"
  }
  force_destroy             = true
  access_log_retention_days = 7
}

run "backend_name_rejected" {
  command = plan

  variables {
    backend = {
      name              = "Bad_Name"
      port              = 8080
      health_check_path = "/healthz"
    }
  }

  expect_failures = [var.backend]
}

run "backend_port_rejected" {
  command = plan

  variables {
    backend = {
      name              = "backend"
      port              = 70000
      health_check_path = "/healthz"
    }
  }

  expect_failures = [var.backend]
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

run "names" {
  command = plan

  assert {
    condition     = aws_s3_bucket.frontend.bucket == "web-dev-us-east-1-123456789012"
    error_message = "The bucket name must be <site>-<env>-<region>-<account>."
  }

  assert {
    condition     = aws_cloudfront_function.spa_fallback.name == "spa-fallback-dev-web"
    error_message = "The function name must be spa-fallback-<env>-<site>."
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
      ]).domain_name == "dev-api-123.us-east-1.elb.amazonaws.com" && one([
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
    error_message = "The policy must be attached to the frontend-deploy role from account/0-bootstrap."
  }

  assert {
    condition     = aws_iam_role_policy.frontend_deploy.name == "edge-dev-web"
    error_message = "The policy name must contain the environment and the site."
  }

  assert {
    condition     = jsondecode(aws_iam_role_policy.frontend_deploy.policy).Statement[3].Resource == ["arn:aws:ssm:us-east-1:123456789012:parameter/infra/dev/us-east-1/edge/*"]
    error_message = "frontend-deploy must read the edge parameters, including those under sites/."
  }

  assert {
    condition = (
      jsondecode(aws_iam_role_policy.frontend_deploy.policy).Statement[1].Resource == ["arn:aws:s3:::web-dev-us-east-1-123456789012/*"] &&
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

run "load_balancer" {
  command = plan

  assert {
    condition = (
      aws_lb.api.name == "dev-api" &&
      aws_lb.api.internal == false &&
      aws_lb.api.load_balancer_type == "application" &&
      aws_lb.api.drop_invalid_header_fields
    )
    error_message = "The load balancer must be an internet-facing application load balancer that drops invalid headers."
  }

  assert {
    condition     = aws_lb_target_group.backend.name == "dev-backend" && aws_lb_target_group.backend.target_type == "ip"
    error_message = "The target group must register pod IPs."
  }

  assert {
    condition = (
      aws_lb_target_group.backend.port == 8080 &&
      aws_lb_target_group.backend.protocol == "HTTP" &&
      aws_lb_target_group.backend.health_check[0].path == "/healthz"
    )
    error_message = "The target group must use the backend port and health check path."
  }

  assert {
    condition = (
      aws_lb_listener.http.port == 80 &&
      aws_lb_listener.http.default_action[0].type == "forward"
    )
    error_message = "The listener must forward HTTP on port 80 to the target group."
  }

  assert {
    condition = (
      aws_vpc_security_group_ingress_rule.alb_from_cloudfront.prefix_list_id == "pl-3b927c52" &&
      aws_vpc_security_group_ingress_rule.alb_from_cloudfront.cidr_ipv4 == null &&
      aws_vpc_security_group_ingress_rule.alb_from_cloudfront.from_port == 80 &&
      aws_vpc_security_group_ingress_rule.alb_from_cloudfront.to_port == 80
    )
    error_message = "Only the CloudFront prefix list may reach the load balancer on port 80."
  }

  assert {
    condition = (
      aws_vpc_security_group_egress_rule.alb_to_backend.cidr_ipv4 == "10.0.0.0/16" &&
      aws_vpc_security_group_egress_rule.alb_to_backend.from_port == 8080 &&
      aws_vpc_security_group_egress_rule.alb_to_backend.to_port == 8080
    )
    error_message = "The load balancer may send only to the backend port inside the VPC."
  }
}

run "ssm_parameters" {
  command = plan

  assert {
    condition = toset(keys(aws_ssm_parameter.edge)) == toset([
      "alb_security_group_id",
      "api_origin_host",
      "sites/web/domain",
      "sites/web/bucket_name",
      "sites/web/distribution_id",
      "sites/web/distribution_arn",
      "backends/backend/target_group_arn",
      "backends/backend/port",
    ])
    error_message = "Unexpected set of SSM parameters."
  }

  assert {
    condition     = alltrue([for k, p in aws_ssm_parameter.edge : p.name == "/infra/dev/us-east-1/edge/${k}"])
    error_message = "SSM parameters must live under /infra/dev/us-east-1/edge/."
  }

  assert {
    condition     = aws_ssm_parameter.edge["sites/web/distribution_id"].value == "E123EXAMPLE"
    error_message = "The distribution ID must be exported."
  }

  assert {
    condition     = aws_ssm_parameter.edge["backends/backend/port"].value == "8080"
    error_message = "The backend port must be exported as a string."
  }

  assert {
    condition     = aws_ssm_parameter.edge["api_origin_host"].value == "dev-api-123.us-east-1.elb.amazonaws.com"
    error_message = "The API origin host must be the load balancer DNS name."
  }
}

run "access_logs" {
  command = plan

  assert {
    condition = (
      aws_cloudwatch_log_delivery_source.access["cloudfront"].resource_arn == "arn:aws:cloudfront::123456789012:distribution/E123EXAMPLE" &&
      aws_cloudwatch_log_delivery_source.access["cloudfront"].log_type == "ACCESS_LOGS" &&
      aws_cloudwatch_log_delivery_source.access["alb"].resource_arn == "arn:aws:elasticloadbalancing:us-east-1:123456789012:loadbalancer/app/dev-api/0123456789abcdef" &&
      aws_cloudwatch_log_delivery_source.access["alb"].log_type == "ALB_ACCESS_LOGS"
    )
    error_message = "CloudFront and the load balancer must send their access logs."
  }

  assert {
    condition = { for k, g in aws_cloudwatch_log_group.access : k => g.name } == {
      alb        = "/aws/vendedlogs/dev/alb-access"
      cloudfront = "/aws/vendedlogs/dev/cloudfront-access"
    }
    error_message = "The log group names must be /aws/vendedlogs/<env>/<source>-access."
  }

  assert {
    condition     = alltrue([for g in aws_cloudwatch_log_group.access : g.retention_in_days == 7])
    error_message = "Log retention must come from access_log_retention_days."
  }
}

run "access_logs_in_another_region" {
  command = plan

  variables {
    region = "eu-west-1"
  }

  assert {
    condition = (
      aws_cloudwatch_log_delivery_source.access["cloudfront"].region == "us-east-1" &&
      aws_cloudwatch_log_group.access["cloudfront"].region == "us-east-1" &&
      aws_cloudwatch_log_delivery_source.access["alb"].region == "eu-west-1"
    )
    error_message = "The CloudFront log delivery must be in us-east-1, and the load balancer log delivery in the region of the stack."
  }
}
