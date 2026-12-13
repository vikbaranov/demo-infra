locals {
  alerts_function_arn = data.aws_ssm_parameter.alerts_function_arn.insecure_value

  # Fluent Bit ships pod logs here (demo-gitops addons/fluent-bit).
  container_log_group = "/eks/${var.cluster_name}/containers"

  # argocd-server logs local logins as: msg="Login successful" login.type=local username=admin
  argocd_admin_login_pattern = "\"argocd-server\" \"Login successful\" \"login.type=local\" \"username=admin\""

  kms_key_event_pattern = jsonencode({
    source      = ["aws.kms"]
    detail-type = ["AWS API Call via CloudTrail"]
    detail = {
      eventSource = ["kms.amazonaws.com"]
      eventName   = ["DisableKey", "ScheduleKeyDeletion"]
      resources   = { ARN = [module.eks.kms_key_arn] }
    }
  })
}

resource "aws_cloudwatch_log_group" "containers" {
  name              = local.container_log_group
  retention_in_days = var.container_log_retention_days
}

resource "aws_cloudwatch_log_metric_filter" "argocd_admin_login" {
  name           = "argocd-admin-login"
  log_group_name = aws_cloudwatch_log_group.containers.name
  pattern        = local.argocd_admin_login_pattern

  metric_transformation {
    namespace = "Security"
    name      = "ArgoCDAdminLogin-${var.cluster_name}"
    value     = "1"
  }
}

resource "aws_cloudwatch_metric_alarm" "argocd_admin_login" {
  alarm_name          = "${var.cluster_name}-argocd-admin-login"
  alarm_description   = "Built-in ArgoCD admin logged in on ${var.cluster_name}"
  namespace           = aws_cloudwatch_log_metric_filter.argocd_admin_login.metric_transformation[0].namespace
  metric_name         = aws_cloudwatch_log_metric_filter.argocd_admin_login.metric_transformation[0].name
  statistic           = "Sum"
  period              = 60
  evaluation_periods  = 1
  threshold           = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [local.alerts_function_arn]
}

# Removed before the key on destroy, so tearing a cluster down does not alert.
resource "aws_cloudwatch_event_rule" "kms_key" {
  name          = "${var.cluster_name}-kms-key-disable"
  description   = "DisableKey or ScheduleKeyDeletion on the ${var.cluster_name} secrets key"
  event_pattern = local.kms_key_event_pattern
}

resource "aws_cloudwatch_event_target" "kms_key" {
  rule = aws_cloudwatch_event_rule.kms_key.name
  arn  = local.alerts_function_arn
}
