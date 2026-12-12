data "aws_partition" "current" {}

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

data "aws_ssm_parameter" "dns_zone_id" {
  name = "/infra/shared/${var.region}/dns/zone_id"
}

data "aws_ssm_parameter" "github_app_secret_arn" {
  name = "/infra/shared/${var.region}/shared/secret_argocd_github_app_arn"
}

ephemeral "aws_secretsmanager_secret_version" "github_app" {
  secret_id = data.aws_ssm_parameter.github_app_secret_arn.insecure_value
}

locals {
  partition  = data.aws_partition.current.partition
  account_id = data.aws_caller_identity.current.account_id

  cluster_name     = data.aws_ssm_parameter.eks["cluster_name"].insecure_value
  cluster_endpoint = data.aws_ssm_parameter.eks["cluster_endpoint"].insecure_value
  cluster_ca_data  = data.aws_ssm_parameter.eks["cluster_certificate_authority_data"].insecure_value

  vpc_id   = data.aws_ssm_parameter.vpc_id.insecure_value
  zone_arn = "arn:${local.partition}:route53:::hostedzone/${data.aws_ssm_parameter.dns_zone_id.insecure_value}"
}
