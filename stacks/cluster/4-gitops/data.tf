data "aws_caller_identity" "current" {}

# The values below are not secrets, so insecure_value is used to keep them readable.
data "aws_ssm_parameter" "eks" {
  for_each = toset([
    "cluster_name",
    "cluster_endpoint",
    "cluster_certificate_authority_data",
    "karpenter_node_role_name",
    "karpenter_interruption_queue_name",
  ])

  name = "/infra/${var.env}/${var.region}/eks/${var.cluster_name}/${each.key}"
}

data "aws_ssm_parameter" "vpc_id" {
  name = "/infra/${var.env}/${var.region}/network/vpc_id"
}

data "aws_ssm_parameter" "github_app_secret_arn" {
  name = "/infra/shared/${var.region}/shared/secret_argocd_github_app_arn"
}

data "aws_ssm_parameters_by_path" "edge_backends" {
  path      = "/infra/${var.env}/${var.region}/edge/backends/"
  recursive = true
}

ephemeral "aws_secretsmanager_secret_version" "github_app" {
  secret_id = data.aws_ssm_parameter.github_app_secret_arn.insecure_value
}

locals {
  account_id = data.aws_caller_identity.current.account_id

  cluster_name     = data.aws_ssm_parameter.eks["cluster_name"].insecure_value
  cluster_endpoint = data.aws_ssm_parameter.eks["cluster_endpoint"].insecure_value
  cluster_ca_data  = data.aws_ssm_parameter.eks["cluster_certificate_authority_data"].insecure_value

  vpc_id = data.aws_ssm_parameter.vpc_id.insecure_value

  # A by-path read marks all values as sensitive. These values are not secrets.
  # The parameter name ends with <backend>/<key>.
  target_group_arns = {
    for name, value in zipmap(
      data.aws_ssm_parameters_by_path.edge_backends.names,
      nonsensitive(data.aws_ssm_parameters_by_path.edge_backends.values),
    ) : reverse(split("/", name))[1] => value if endswith(name, "/target_group_arn")
  }
}
