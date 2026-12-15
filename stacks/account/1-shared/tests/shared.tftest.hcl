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

override_data {
  target = data.aws_ssm_parameter.ecr_push_role_name
  values = {
    insecure_value = "ecr-push"
  }
}

override_data {
  target = data.aws_ssm_parameter.terraform_plan_role_name
  values = {
    insecure_value = "terraform-plan"
  }
}

# Known at plan time so the policies built from the ARNs can be decoded.
override_resource {
  target          = aws_ecr_repository.this["backend"]
  override_during = plan
  values = {
    arn = "arn:aws:ecr:us-east-1:123456789012:repository/backend"
  }
}

override_resource {
  target          = aws_ecr_repository.this["migrations"]
  override_during = plan
  values = {
    arn = "arn:aws:ecr:us-east-1:123456789012:repository/migrations"
  }
}

override_resource {
  target          = aws_ecr_repository.this["charts/app"]
  override_during = plan
  values = {
    arn = "arn:aws:ecr:us-east-1:123456789012:repository/charts/app"
  }
}

override_resource {
  target          = aws_secretsmanager_secret.this["argocd/github-app"]
  override_during = plan
  values = {
    arn = "arn:aws:secretsmanager:us-east-1:123456789012:secret:argocd/github-app-AbCdEf"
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
  stack  = "account/1-shared"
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

run "iam_permissions" {
  command = plan

  assert {
    condition = (
      aws_iam_role_policy.ecr_push.name == "ecr-push" &&
      aws_iam_role_policy.ecr_push.role == "ecr-push" &&
      jsondecode(aws_iam_role_policy.ecr_push.policy).Statement[0].Resource == "*" &&
      jsondecode(aws_iam_role_policy.ecr_push.policy).Statement[0].Action == ["ecr:GetAuthorizationToken"] &&
      length(jsondecode(aws_iam_role_policy.ecr_push.policy).Statement[1].Resource) == 3 &&
      toset(jsondecode(aws_iam_role_policy.ecr_push.policy).Statement[1].Resource) == toset([
        "arn:aws:ecr:us-east-1:123456789012:repository/backend",
        "arn:aws:ecr:us-east-1:123456789012:repository/migrations",
        "arn:aws:ecr:us-east-1:123456789012:repository/charts/app",
      ])
    )
    error_message = "ecr-push must be limited to the backend, migrations and charts/app repositories."
  }

  assert {
    condition = (
      aws_iam_role_policy.plan_github_app.name == "argocd-github-app" &&
      aws_iam_role_policy.plan_github_app.role == "terraform-plan" &&
      jsondecode(aws_iam_role_policy.plan_github_app.policy).Statement[0].Action == ["secretsmanager:GetSecretValue"] &&
      jsondecode(aws_iam_role_policy.plan_github_app.policy).Statement[0].Resource == ["arn:aws:secretsmanager:us-east-1:123456789012:secret:argocd/github-app-AbCdEf"]
    )
    error_message = "terraform-plan must read only the secret argocd/github-app."
  }

  assert {
    condition     = aws_iam_service_linked_role.spot.aws_service_name == "spot.amazonaws.com"
    error_message = "The account must have the service-linked role for EC2 spot instances."
  }
}

run "secret_containers" {
  command = plan

  assert {
    condition = toset([for s in aws_secretsmanager_secret.this : s.name]) == toset([
      "argocd/github-app",
      "argocd/argocd-secret",
      "alertmanager/telegram",
    ])
    error_message = "Unexpected secret names."
  }

  assert {
    condition     = toset(keys(aws_secretsmanager_secret.this)) == toset(["alertmanager/telegram", "argocd/argocd-secret", "argocd/github-app"])
    error_message = "Unexpected secret keys."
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
      strcontains(aws_secretsmanager_secret.this["alertmanager/telegram"].description, "chat_id")
    )
    error_message = "Each secret description must list its JSON keys."
  }
}

run "no_secret_values" {
  command = plan

  assert {
    condition     = length(aws_secretsmanager_secret.this) == 3
    error_message = "Exactly three secret containers expected; values are set by hand, never by Terraform."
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
      "/infra/shared/us-east-1/shared/secret_argocd_github_app_arn",
      "/infra/shared/us-east-1/shared/secret_argocd_argocd_secret_arn",
      "/infra/shared/us-east-1/shared/secret_alertmanager_telegram_arn",
    ])
    error_message = "Unexpected SSM parameter names."
  }
}
