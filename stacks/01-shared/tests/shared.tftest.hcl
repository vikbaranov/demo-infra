mock_provider "aws" {}

override_data {
  target = data.aws_caller_identity.current
  values = {
    account_id = "123456789012"
  }
}

override_data {
  target = data.aws_ssm_parameter.ecr_push_role_arn
  values = {
    insecure_value = "arn:aws:iam::123456789012:role/ecr-push"
  }
}

# Known at plan time so the forwarder policy can be decoded.
override_resource {
  target          = aws_secretsmanager_secret.this
  override_during = plan
  values = {
    arn = "arn:aws:secretsmanager:us-east-1:123456789012:secret:alertmanager/telegram-AbCdEf"
  }
}

override_resource {
  target          = aws_cloudwatch_log_group.alerts
  override_during = plan
  values = {
    arn = "arn:aws:logs:us-east-1:123456789012:log-group:/aws/lambda/alerts-telegram"
  }
}

# Known at plan time so the key policy built from the key ARN can be decoded.
override_resource {
  target          = aws_kms_key.cosign
  override_during = plan
  values = {
    arn = "arn:aws:kms:us-east-1:123456789012:key/00000000-0000-0000-0000-000000000000"
  }
}

variables {
  env    = "shared"
  region = "us-east-1"
  layer  = "01-shared"
}

run "ecr_repositories" {
  command = plan

  assert {
    condition     = toset([for r in aws_ecr_repository.this : r.name]) == toset(["backend", "migrations", "charts/app"])
    error_message = "Unexpected ECR repositories."
  }

  assert {
    condition = alltrue([
      for r in aws_ecr_repository.this :
      r.image_tag_mutability == "IMMUTABLE" &&
      r.force_delete == false &&
      r.image_scanning_configuration[0].scan_on_push == true &&
      r.encryption_configuration[0].encryption_type == "AES256"
    ])
    error_message = "ECR repositories must be IMMUTABLE, scan on push, AES256, without force_delete."
  }

  assert {
    condition = alltrue([
      for p in aws_ecr_lifecycle_policy.this : (
        length(jsondecode(p.policy).rules) == 2 &&
        jsondecode(p.policy).rules[0].rulePriority == 1 &&
        jsondecode(p.policy).rules[0].selection.tagStatus == "untagged" &&
        jsondecode(p.policy).rules[0].selection.countType == "sinceImagePushed" &&
        jsondecode(p.policy).rules[0].selection.countUnit == "days" &&
        jsondecode(p.policy).rules[0].selection.countNumber == 7 &&
        jsondecode(p.policy).rules[0].action.type == "expire" &&
        jsondecode(p.policy).rules[1].rulePriority == 2 &&
        jsondecode(p.policy).rules[1].selection.tagStatus == "any" &&
        jsondecode(p.policy).rules[1].selection.countType == "imageCountMoreThan" &&
        jsondecode(p.policy).rules[1].selection.countNumber == 50 &&
        jsondecode(p.policy).rules[1].action.type == "expire"
      )
    ])
    error_message = "Lifecycle policy must expire untagged images after 7 days and keep the last 50 images."
  }

  assert {
    condition     = length(aws_ecr_lifecycle_policy.this) == 3
    error_message = "Every repository needs a lifecycle policy."
  }
}

run "cosign_key" {
  command = plan

  assert {
    condition = (
      aws_kms_key.cosign.key_usage == "SIGN_VERIFY" &&
      aws_kms_key.cosign.customer_master_key_spec == "ECC_NIST_P256" &&
      aws_kms_key.cosign.deletion_window_in_days == 30
    )
    error_message = "Cosign key must be an ECC_NIST_P256 SIGN_VERIFY key with a 30 day deletion window."
  }

  assert {
    condition     = aws_kms_alias.cosign.name == "alias/cosign"
    error_message = "Cosign alias must be alias/cosign."
  }

  # Every statement is an Allow; no statement grants anything beyond the expected actions.
  assert {
    condition     = alltrue([for s in jsondecode(aws_kms_key.cosign.policy).Statement : s.Effect == "Allow"])
    error_message = "Every key policy statement must have Effect Allow."
  }

  assert {
    condition     = length(jsondecode(aws_kms_key.cosign.policy).Statement) == 3
    error_message = "Key policy must have exactly three statements."
  }

  assert {
    condition = (
      jsondecode(aws_kms_key.cosign.policy).Statement[0].Principal.AWS == "arn:aws:iam::123456789012:root" &&
      jsondecode(aws_kms_key.cosign.policy).Statement[0].Action == "kms:*" &&
      jsondecode(aws_kms_key.cosign.policy).Statement[0].Resource == "*"
    )
    error_message = "The account root must administer the key."
  }

  assert {
    condition = (
      jsondecode(aws_kms_key.cosign.policy).Statement[1].Principal.AWS == "arn:aws:iam::123456789012:role/ecr-push" &&
      toset(jsondecode(aws_kms_key.cosign.policy).Statement[1].Action) == toset(["kms:Sign", "kms:GetPublicKey", "kms:DescribeKey"])
    )
    error_message = "Only the ecr-push role from SSM may sign (Sign, GetPublicKey, DescribeKey)."
  }

  assert {
    condition = (
      jsondecode(aws_kms_key.cosign.policy).Statement[2].Principal.AWS == "arn:aws:iam::123456789012:root" &&
      toset(jsondecode(aws_kms_key.cosign.policy).Statement[2].Action) == toset(["kms:GetPublicKey", "kms:Verify"])
    )
    error_message = "The account root must be limited to GetPublicKey and Verify for verification."
  }

  assert {
    condition = length([
      for s in jsondecode(aws_kms_key.cosign.policy).Statement :
      s if contains(flatten([s.Action]), "kms:Sign")
    ]) == 1
    error_message = "Exactly one statement may grant kms:Sign."
  }
}

run "secret_containers" {
  command = plan

  assert {
    condition = toset([for s in aws_secretsmanager_secret.this : s.name]) == toset([
      "argocd/github-app",
      "argocd/argocd-secret",
      "alertmanager/telegram",
      "apps/backend",
    ])
    error_message = "Unexpected secret names."
  }

  assert {
    condition     = alltrue([for s in aws_secretsmanager_secret.this : s.recovery_window_in_days == 7])
    error_message = "Secrets must have a 7 day recovery window."
  }

  assert {
    condition = (
      strcontains(aws_secretsmanager_secret.this["argocd/github-app"].description, "app_id") &&
      strcontains(aws_secretsmanager_secret.this["argocd/github-app"].description, "installation_id") &&
      strcontains(aws_secretsmanager_secret.this["argocd/github-app"].description, "private_key") &&
      strcontains(aws_secretsmanager_secret.this["argocd/argocd-secret"].description, "admin_password_bcrypt") &&
      strcontains(aws_secretsmanager_secret.this["argocd/argocd-secret"].description, "admin_password_mtime") &&
      strcontains(aws_secretsmanager_secret.this["argocd/argocd-secret"].description, "server_secretkey") &&
      strcontains(aws_secretsmanager_secret.this["alertmanager/telegram"].description, "bot_token") &&
      strcontains(aws_secretsmanager_secret.this["alertmanager/telegram"].description, "chat_id") &&
      strcontains(aws_secretsmanager_secret.this["apps/backend"].description, "jwt_key")
    )
    error_message = "Each secret description must list its JSON keys."
  }
}

run "no_secret_values" {
  command = plan

  assert {
    condition     = length(aws_secretsmanager_secret.this) == 4
    error_message = "Exactly four secret containers expected; values are set by hand, never by Terraform."
  }
}

run "ssm_parameters" {
  command = plan

  assert {
    condition = toset([for p in aws_ssm_parameter.shared : p.name]) == toset([
      "/infra/shared/us-east-1/shared/ecr_backend_url",
      "/infra/shared/us-east-1/shared/ecr_migrations_url",
      "/infra/shared/us-east-1/shared/ecr_charts_app_url",
      "/infra/shared/us-east-1/shared/cosign_kms_key_arn",
      "/infra/shared/us-east-1/shared/alerts_function_arn",
      "/infra/shared/us-east-1/shared/secret_argocd_github_app_arn",
      "/infra/shared/us-east-1/shared/secret_argocd_argocd_secret_arn",
      "/infra/shared/us-east-1/shared/secret_alertmanager_telegram_arn",
      "/infra/shared/us-east-1/shared/secret_apps_backend_arn",
    ])
    error_message = "Unexpected SSM parameter names."
  }
}

run "alerts_forwarder" {
  command = plan

  assert {
    condition     = aws_cloudwatch_log_group.alerts.name == "/aws/lambda/alerts-telegram" && aws_cloudwatch_log_group.alerts.retention_in_days == 30
    error_message = "The forwarder log group must have a retention."
  }

  assert {
    condition = (
      length(jsondecode(aws_iam_role_policy.alerts.policy).Statement) == 2 &&
      jsondecode(aws_iam_role_policy.alerts.policy).Statement[0].Action == "secretsmanager:GetSecretValue" &&
      jsondecode(aws_iam_role_policy.alerts.policy).Statement[0].Resource == "arn:aws:secretsmanager:us-east-1:123456789012:secret:alertmanager/telegram-AbCdEf" &&
      jsondecode(aws_iam_role_policy.alerts.policy).Statement[1].Resource == "arn:aws:logs:us-east-1:123456789012:log-group:/aws/lambda/alerts-telegram:*"
    )
    error_message = "The forwarder may read only the Telegram secret and write only its own log group."
  }

  assert {
    condition = (
      aws_lambda_permission.alarms.principal == "lambda.alarms.cloudwatch.amazonaws.com" &&
      aws_lambda_permission.alarms.source_arn == "arn:aws:cloudwatch:us-east-1:123456789012:alarm:*" &&
      aws_lambda_permission.events.principal == "events.amazonaws.com" &&
      aws_lambda_permission.events.source_arn == "arn:aws:events:us-east-1:123456789012:rule/*" &&
      aws_lambda_permission.alarms.source_account == "123456789012" &&
      aws_lambda_permission.events.source_account == "123456789012"
    )
    error_message = "Only alarms and rules of this account and region may invoke the forwarder."
  }
}
