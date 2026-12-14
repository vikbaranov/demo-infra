data "aws_caller_identity" "current" {}

# AWS no longer validates the thumbprint for this issuer, so none is configured.
resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}
