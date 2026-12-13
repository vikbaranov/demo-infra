mock_provider "aws" {}

override_data {
  target = data.aws_caller_identity.current
  values = {
    account_id = "123456789012"
  }
}

# Known at plan time so the trust policies built from the provider ARN can be decoded.
override_resource {
  target          = aws_iam_openid_connect_provider.github
  override_during = plan
  values = {
    arn = "arn:aws:iam::123456789012:oidc-provider/token.actions.githubusercontent.com"
  }
}

variables {
  env             = "shared"
  region          = "us-east-1"
  layer           = "00-bootstrap"
  github_owner    = "vikbaranov"
  github_owner_id = 100
  github_repo_ids = {
    demo-infra           = 1
    realworld-backend-go = 2
    demo-helm-charts     = 3
  }
}

run "trust_policies" {
  command = plan

  # ecr-push: exact subs, no pull_request, no wildcard in the repository name
  assert {
    condition = (
      length(jsondecode(aws_iam_role.ecr_push.assume_role_policy).Statement) == 2 &&
      jsondecode(aws_iam_role.ecr_push.assume_role_policy).Statement[0].Condition.StringEquals["token.actions.githubusercontent.com:sub"] == ["repo:vikbaranov@100/realworld-backend-go@2:ref:refs/heads/main"] &&
      jsondecode(aws_iam_role.ecr_push.assume_role_policy).Statement[1].Condition.StringLike["token.actions.githubusercontent.com:sub"] == ["repo:vikbaranov@100/demo-helm-charts@3:ref:refs/tags/v*"]
    )
    error_message = "ecr-push trust must allow only the backend main branch (StringEquals) and demo-helm-charts v* tags (StringLike)."
  }

  assert {
    condition     = !strcontains(aws_iam_role.ecr_push.assume_role_policy, "pull_request")
    error_message = "ecr-push trust must not allow pull_request."
  }

  # The only wildcard allowed is the trailing one on the tag ref.
  assert {
    condition = alltrue([
      for s in jsondecode(aws_iam_role.ecr_push.assume_role_policy).Statement :
      alltrue([
        for sub in flatten([for op, kv in s.Condition : kv["token.actions.githubusercontent.com:sub"] if contains(keys(kv), "token.actions.githubusercontent.com:sub")]) :
        !strcontains(split(":", sub)[1], "*")
      ])
    ])
    error_message = "ecr-push trust must not use wildcards in the repository name."
  }

  assert {
    condition = alltrue([
      for r in [aws_iam_role.terraform_plan, aws_iam_role.terraform_apply, aws_iam_role.ecr_push] :
      alltrue([
        for s in jsondecode(r.assume_role_policy).Statement :
        s.Condition.StringEquals["token.actions.githubusercontent.com:aud"] == "sts.amazonaws.com"
      ])
    ])
    error_message = "Every role statement must pin aud to sts.amazonaws.com."
  }

  assert {
    condition = (
      jsondecode(aws_iam_role.terraform_apply.assume_role_policy).Statement[0].Condition.StringEquals["token.actions.githubusercontent.com:sub"] == [
        "repo:vikbaranov@100/demo-infra@1:environment:dev",
        "repo:vikbaranov@100/demo-infra@1:environment:shared",
      ]
    )
    error_message = "terraform-apply trust must allow only the dev and shared environments."
  }

  assert {
    condition = (
      jsondecode(aws_iam_role.terraform_plan.assume_role_policy).Statement[0].Condition.StringEquals["token.actions.githubusercontent.com:sub"] == [
        "repo:vikbaranov@100/demo-infra@1:pull_request",
        "repo:vikbaranov@100/demo-infra@1:ref:refs/heads/main",
      ]
    )
    error_message = "terraform-plan trust must allow only pull requests and main of demo-infra."
  }

  assert {
    condition     = alltrue([for r in [aws_iam_role.terraform_plan, aws_iam_role.terraform_apply, aws_iam_role.ecr_push] : r.max_session_duration == 3600])
    error_message = "max_session_duration must be 3600."
  }

  assert {
    condition = (
      aws_iam_role.terraform_plan.name == "terraform-plan" &&
      aws_iam_role.terraform_apply.name == "terraform-apply" &&
      aws_iam_role.ecr_push.name == "ecr-push"
    )
    error_message = "Unexpected role names."
  }
}

run "permissions" {
  command = plan

  assert {
    condition = (
      jsondecode(aws_iam_role_policy.terraform_plan_lock.policy).Statement[0].Resource == ["arn:aws:s3:::demo-tfstate-123456789012/*.tflock"] &&
      jsondecode(aws_iam_role_policy.terraform_plan_lock.policy).Statement[0].Action == ["s3:PutObject", "s3:DeleteObject"]
    )
    error_message = "terraform-plan lock policy must be limited to the .tflock objects of the state bucket."
  }

  assert {
    condition     = endswith(aws_iam_role_policy_attachment.terraform_plan_readonly.policy_arn, ":policy/ReadOnlyAccess")
    error_message = "terraform-plan must use ReadOnlyAccess."
  }

  assert {
    condition     = endswith(aws_iam_role_policy_attachment.terraform_apply_admin.policy_arn, ":policy/AdministratorAccess")
    error_message = "terraform-apply must use AdministratorAccess."
  }

  assert {
    condition = (
      jsondecode(aws_iam_role_policy.ecr_push.policy).Statement[0].Resource == "*" &&
      jsondecode(aws_iam_role_policy.ecr_push.policy).Statement[0].Action == ["ecr:GetAuthorizationToken"] &&
      jsondecode(aws_iam_role_policy.ecr_push.policy).Statement[1].Resource == [
        "arn:aws:ecr:us-east-1:123456789012:repository/backend",
        "arn:aws:ecr:us-east-1:123456789012:repository/migrations",
        "arn:aws:ecr:us-east-1:123456789012:repository/charts/app",
      ]
    )
    error_message = "ecr-push must be limited to the backend, migrations and charts/app repositories."
  }
}

run "oidc_provider" {
  command = plan

  assert {
    condition     = aws_iam_openid_connect_provider.github.url == "https://token.actions.githubusercontent.com" && aws_iam_openid_connect_provider.github.client_id_list == toset(["sts.amazonaws.com"])
    error_message = "Unexpected GitHub OIDC provider settings."
  }
}

run "ssm_parameters" {
  command = plan

  assert {
    condition = toset([for p in aws_ssm_parameter.bootstrap : p.name]) == toset([
      "/infra/shared/us-east-1/bootstrap/github_oidc_provider_arn",
      "/infra/shared/us-east-1/bootstrap/terraform_plan_role_arn",
      "/infra/shared/us-east-1/bootstrap/terraform_apply_role_arn",
      "/infra/shared/us-east-1/bootstrap/ecr_push_role_arn",
      "/infra/shared/us-east-1/bootstrap/restore_check_role_arn",
    ])
    error_message = "Unexpected SSM parameter names."
  }
}
run "restore_check_role" {
  command = plan

  assert {
    condition = (
      aws_iam_role.restore_check.name == "restore-check" &&
      aws_iam_role.restore_check.max_session_duration == 3600 &&
      jsondecode(aws_iam_role.restore_check.assume_role_policy).Statement[0].Condition.StringEquals["token.actions.githubusercontent.com:sub"] == ["repo:vikbaranov@100/demo-infra@1:ref:refs/heads/main"] &&
      jsondecode(aws_iam_role.restore_check.assume_role_policy).Statement[0].Condition.StringEquals["token.actions.githubusercontent.com:aud"] == "sts.amazonaws.com"
    )
    error_message = "restore-check trust must allow only main of demo-infra."
  }

  # Every write action is limited to restore-check-* resources; only describes use "*".
  assert {
    condition = alltrue([
      for s in jsondecode(aws_iam_role_policy.restore_check.policy).Statement :
      s.Effect == "Allow" && (
        s.Resource != "*" || alltrue([for a in flatten([s.Action]) : startswith(a, "rds:Describe")])
      )
    ])
    error_message = "Only rds:Describe* may use Resource \"*\"."
  }

  assert {
    condition = alltrue([
      for s in jsondecode(aws_iam_role_policy.restore_check.policy).Statement :
      alltrue([
        for r in flatten([s.Resource]) : strcontains(r, "restore-check")
      ]) if contains(["ManageTemporaryInstance", "SetPassword", "RunSmokeQuery", "WatchSmokeQuery", "PassTaskRole", "ReadSmokeQueryLogs"], s.Sid)
    ])
    error_message = "Modify, delete, ECS, PassRole, secret and log access must be scoped to restore-check resources."
  }

  assert {
    condition = (
      [for s in jsondecode(aws_iam_role_policy.restore_check.policy).Statement : s.Condition.StringEquals["iam:PassedToService"] if s.Sid == "PassTaskRole"] == ["ecs-tasks.amazonaws.com"]
    )
    error_message = "The role may pass restore-check roles only to ECS tasks."
  }

  assert {
    condition = alltrue([
      for s in jsondecode(aws_iam_role_policy.restore_check.policy).Statement :
      !contains(flatten([s.Action]), "secretsmanager:GetSecretValue")
    ])
    error_message = "The workflow must not read secrets."
  }
}
