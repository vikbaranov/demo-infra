locals {
  ssm_prefix = "/infra/${var.env}/${var.region}/shared"

  ssm_values = merge(
    {
      ecr_backend_url     = aws_ecr_repository.this["backend"].repository_url
      ecr_migrations_url  = aws_ecr_repository.this["migrations"].repository_url
      ecr_charts_app_url  = aws_ecr_repository.this["charts/app"].repository_url
      cosign_kms_key_arn  = aws_kms_key.cosign.arn
      alerts_function_arn = aws_lambda_function.alerts.arn
    },
    { for name, s in aws_secretsmanager_secret.this : "secret_${replace(name, "/[/-]/", "_")}_arn" => s.arn },
  )
}

resource "aws_ssm_parameter" "shared" {
  for_each = local.ssm_values

  name  = "${local.ssm_prefix}/${each.key}"
  type  = "String"
  value = each.value
}
