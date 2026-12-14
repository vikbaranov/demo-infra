data "aws_partition" "current" {}

data "aws_caller_identity" "current" {}

data "aws_ssm_parameter" "dns_zone_id" {
  name = "/infra/shared/${var.region}/dns/zone_id"
}

locals {
  partition  = data.aws_partition.current.partition
  account_id = data.aws_caller_identity.current.account_id

  zone_arn = "arn:${local.partition}:route53:::hostedzone/${data.aws_ssm_parameter.dns_zone_id.insecure_value}"
}
