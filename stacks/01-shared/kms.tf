data "aws_caller_identity" "current" {}

# The role ARN is not a secret, so insecure_value is used to keep it readable.
data "aws_ssm_parameter" "ecr_push_role_arn" {
  name = "/infra/shared/${var.region}/bootstrap/ecr_push_role_arn"
}

locals {
  account_root_arn = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"
  ecr_push_arn     = data.aws_ssm_parameter.ecr_push_role_arn.insecure_value

  # Built with jsonencode (not a policy document data source) so tests can decode it.
  cosign_key_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AccountAdministration"
        Effect    = "Allow"
        Principal = { AWS = local.account_root_arn }
        Action    = "kms:*"
        Resource  = "*"
      },
      {
        Sid       = "EcrPushSign"
        Effect    = "Allow"
        Principal = { AWS = local.ecr_push_arn }
        Action    = ["kms:Sign", "kms:GetPublicKey", "kms:DescribeKey"]
        Resource  = "*"
      },
      {
        Sid       = "Verify"
        Effect    = "Allow"
        Principal = { AWS = local.account_root_arn }
        Action    = ["kms:GetPublicKey", "kms:Verify"]
        Resource  = "*"
      },
    ]
  })
}

resource "aws_kms_key" "cosign" {
  description              = "Cosign image signing key"
  key_usage                = "SIGN_VERIFY"
  customer_master_key_spec = "ECC_NIST_P256"
  deletion_window_in_days  = 30
  policy                   = local.cosign_key_policy
}

resource "aws_kms_alias" "cosign" {
  name          = "alias/cosign"
  target_key_id = aws_kms_key.cosign.key_id
}
