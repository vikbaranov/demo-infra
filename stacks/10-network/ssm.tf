locals {
  ssm_prefix = "/infra/${var.env}/${var.region}/network"

  ssm_values = {
    vpc_id                = module.vpc.vpc_id
    vpc_cidr              = module.vpc.vpc_cidr_block
    azs                   = jsonencode(local.azs)
    public_subnet_ids     = jsonencode(module.vpc.public_subnets)
    private_subnet_ids    = jsonencode(module.vpc.private_subnets)
    database_subnet_ids   = jsonencode(module.vpc.database_subnets)
    database_subnet_cidrs = jsonencode(module.vpc.database_subnets_cidr_blocks)
  }
}

resource "aws_ssm_parameter" "network" {
  for_each = local.ssm_values

  name  = "${local.ssm_prefix}/${each.key}"
  type  = "String"
  value = each.value
}
