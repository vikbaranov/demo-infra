locals {
  account_id           = data.aws_caller_identity.current.account_id
  alerts_function_name = "alerts-telegram"

  alerts_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = "secretsmanager:GetSecretValue"
        Resource = aws_secretsmanager_secret.this["alertmanager/telegram"].arn
      },
      {
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = "${aws_cloudwatch_log_group.alerts.arn}:*"
      },
    ]
  })
}

data "archive_file" "alerts" {
  type        = "zip"
  source_dir  = "${path.module}/functions/alerts-telegram"
  output_path = "${path.module}/.build/alerts-telegram.zip"
}

resource "aws_cloudwatch_log_group" "alerts" {
  name              = "/aws/lambda/${local.alerts_function_name}"
  retention_in_days = var.alerts_log_retention_days
}

resource "aws_iam_role" "alerts" {
  name = local.alerts_function_name
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "lambda.amazonaws.com" }
    }]
  })
}

resource "aws_iam_role_policy" "alerts" {
  name   = local.alerts_function_name
  role   = aws_iam_role.alerts.id
  policy = local.alerts_policy
}

resource "aws_lambda_function" "alerts" {
  function_name    = local.alerts_function_name
  description      = "Forwards CloudWatch alarms and EventBridge events to Telegram"
  role             = aws_iam_role.alerts.arn
  runtime          = "python3.13"
  handler          = "main.handler"
  filename         = data.archive_file.alerts.output_path
  source_code_hash = data.archive_file.alerts.output_base64sha256
  timeout          = 15
  memory_size      = 128

  environment {
    variables = {
      TELEGRAM_SECRET_ARN = aws_secretsmanager_secret.this["alertmanager/telegram"].arn
    }
  }

  logging_config {
    log_format = "Text"
    log_group  = aws_cloudwatch_log_group.alerts.name
  }

  depends_on = [aws_iam_role_policy.alerts]
}

# Any alarm or rule in this account and region may notify, so per-cluster layers need no permission of their own.
resource "aws_lambda_permission" "alarms" {
  statement_id   = "cloudwatch-alarms"
  action         = "lambda:InvokeFunction"
  function_name  = aws_lambda_function.alerts.function_name
  principal      = "lambda.alarms.cloudwatch.amazonaws.com"
  source_account = local.account_id
  source_arn     = "arn:aws:cloudwatch:${var.region}:${local.account_id}:alarm:*"
}

resource "aws_lambda_permission" "events" {
  statement_id   = "eventbridge-rules"
  action         = "lambda:InvokeFunction"
  function_name  = aws_lambda_function.alerts.function_name
  principal      = "events.amazonaws.com"
  source_account = local.account_id
  source_arn     = "arn:aws:events:${var.region}:${local.account_id}:rule/*"
}
