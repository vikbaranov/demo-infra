# Controller role with Pod Identity association, node role with its access entry,
# and the spot interruption queue with its EventBridge rules.
module "karpenter" {
  source  = "terraform-aws-modules/eks/aws//modules/karpenter"
  version = "21.30.2"

  cluster_name = module.eks.cluster_name

  namespace                       = local.karpenter.namespace
  service_account                 = local.karpenter.service_account
  create_pod_identity_association = local.karpenter.create_pod_identity_association

  create_access_entry = local.karpenter.create_access_entry
  access_entry_type   = local.karpenter.access_entry_type

  node_iam_role_additional_policies = local.karpenter.node_iam_role_additional_policies
}
