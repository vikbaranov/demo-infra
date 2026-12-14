locals {
  app_secrets = {
    backend = "JSON keys: jwt_key."
  }
}

# The value is set by hand.
resource "aws_secretsmanager_secret" "app" {
  for_each = local.app_secrets

  name                    = "apps/${var.env}/${each.key}"
  description             = each.value
  recovery_window_in_days = 7
}
