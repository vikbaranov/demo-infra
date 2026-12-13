locals {
  managed_rule_groups = {
    AWSManagedRulesCommonRuleSet = {
      priority = 10
      # Article bodies can exceed the 8 KB body limit of this rule, so it only counts.
      count_rules = ["SizeRestrictions_BODY"]
    }
    AWSManagedRulesKnownBadInputsRuleSet = {
      priority    = 20
      count_rules = []
    }
    AWSManagedRulesAmazonIpReputationList = {
      priority    = 30
      count_rules = []
    }
  }
}

resource "aws_wafv2_web_acl" "this" {
  name  = "edge-${var.env}"
  scope = "CLOUDFRONT"

  default_action {
    allow {}
  }

  dynamic "rule" {
    for_each = local.managed_rule_groups

    content {
      name     = rule.key
      priority = rule.value.priority

      override_action {
        none {}
      }

      statement {
        managed_rule_group_statement {
          vendor_name = "AWS"
          name        = rule.key

          dynamic "rule_action_override" {
            for_each = rule.value.count_rules

            content {
              name = rule_action_override.value

              action_to_use {
                count {}
              }
            }
          }
        }
      }

      visibility_config {
        cloudwatch_metrics_enabled = true
        metric_name                = rule.key
        sampled_requests_enabled   = true
      }
    }
  }

  rule {
    name     = "RateLimitPerIp"
    priority = 40

    action {
      block {}
    }

    statement {
      rate_based_statement {
        limit                 = var.waf_rate_limit
        aggregate_key_type    = "IP"
        evaluation_window_sec = 300
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "RateLimitPerIp"
      sampled_requests_enabled   = true
    }
  }

  visibility_config {
    cloudwatch_metrics_enabled = true
    metric_name                = "edge-${var.env}"
    sampled_requests_enabled   = true
  }
}
