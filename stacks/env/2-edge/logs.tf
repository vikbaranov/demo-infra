locals {
  access_logs = {
    cloudfront = {
      resource_arn = aws_cloudfront_distribution.this.arn
      log_type     = "ACCESS_LOGS"
      # CloudFront is a global service. Its log delivery exists only in this region.
      region = "us-east-1"
      record_fields = [
        "date",
        "time",
        "x-edge-request-id",
        "x-edge-location",
        "c-ip",
        "cs(User-Agent)",
        "cs-method",
        "cs-uri-stem",
        "cs-uri-query",
        "sc-status",
        "sc-bytes",
        "x-edge-result-type",
        "x-edge-detailed-result-type",
        "time-taken",
        "time-to-first-byte",
        "origin-fbl",
      ]
    }
    alb = {
      resource_arn  = aws_lb.api.arn
      log_type      = "ALB_ACCESS_LOGS"
      region        = var.region
      record_fields = null
    }
  }
}

resource "aws_cloudwatch_log_group" "access" {
  for_each = local.access_logs

  region            = each.value.region
  name              = "/aws/vendedlogs/${var.env}/${each.key}-access"
  retention_in_days = var.access_log_retention_days
}

resource "aws_cloudwatch_log_delivery_source" "access" {
  for_each = local.access_logs

  region       = each.value.region
  name         = "${var.env}-${each.key}-access"
  log_type     = each.value.log_type
  resource_arn = each.value.resource_arn
}

resource "aws_cloudwatch_log_delivery_destination" "access" {
  for_each = local.access_logs

  region        = each.value.region
  name          = "${var.env}-${each.key}-access"
  output_format = "json"

  delivery_destination_configuration {
    destination_resource_arn = aws_cloudwatch_log_group.access[each.key].arn
  }
}

resource "aws_cloudwatch_log_delivery" "access" {
  for_each = local.access_logs

  region                   = each.value.region
  delivery_source_name     = aws_cloudwatch_log_delivery_source.access[each.key].name
  delivery_destination_arn = aws_cloudwatch_log_delivery_destination.access[each.key].arn

  record_fields = each.value.record_fields
}
