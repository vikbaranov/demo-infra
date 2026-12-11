# Containers only: values are set by hand and never managed by Terraform.
locals {
  secrets = {
    "argocd/github-app"     = "JSON keys: app_id, installation_id, private_key."
    "argocd/argocd-secret"  = "JSON keys: admin_password_bcrypt, admin_password_mtime, server_secretkey."
    "alertmanager/telegram" = "JSON keys: bot_token, chat_id."
    "apps/backend"          = "JSON keys: jwt_key."
  }
}

resource "aws_secretsmanager_secret" "this" {
  for_each = local.secrets

  name                    = each.key
  description             = each.value
  recovery_window_in_days = 7
}
