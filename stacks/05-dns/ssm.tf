locals {
  ssm_prefix = "/infra/${var.env}/${var.region}/dns"

  ssm_values = {
    zone_id   = aws_route53_zone.this.zone_id
    zone_name = aws_route53_zone.this.name
  }
}

resource "aws_ssm_parameter" "dns" {
  for_each = local.ssm_values

  name  = "${local.ssm_prefix}/${each.key}"
  type  = "String"
  value = each.value
}
