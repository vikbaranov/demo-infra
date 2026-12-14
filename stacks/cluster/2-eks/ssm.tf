locals {
  ssm_prefix = "/infra/${var.env}/${var.region}/eks/${var.cluster_name}"

  ssm_values = {
    cluster_name                       = module.eks.cluster_name
    cluster_endpoint                   = module.eks.cluster_endpoint
    cluster_certificate_authority_data = module.eks.cluster_certificate_authority_data
    node_security_group_id             = module.eks.node_security_group_id
    cluster_security_group_id          = module.eks.cluster_security_group_id
    kms_key_arn                        = module.eks.kms_key_arn
    karpenter_node_role_name           = module.karpenter.node_iam_role_name
    karpenter_interruption_queue_name  = module.karpenter.queue_name
  }
}

resource "aws_ssm_parameter" "eks" {
  for_each = local.ssm_values

  name  = "${local.ssm_prefix}/${each.key}"
  type  = "String"
  value = each.value
}
