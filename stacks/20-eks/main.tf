locals {
  partition = data.aws_partition.current.partition
  account   = data.aws_caller_identity.current.account_id

  terraform_admin_arn = "arn:${local.partition}:iam::${local.account}:role/terraform-admin"
  terraform_apply_arn = data.aws_ssm_parameter.terraform_apply_role_arn.insecure_value

  # Cluster-level module arguments, grouped so the tests can read them.
  cluster = {
    authentication_mode = "API"
    # The creator (terraform-admin) already has an explicit access entry; an implicit one
    # would fail the apply with ResourceInUseException.
    enable_cluster_creator_admin_permissions = false

    endpoint_private_access      = true
    endpoint_public_access       = true
    endpoint_public_access_cidrs = var.admin_cidrs

    enabled_log_types                      = ["api", "audit", "authenticator"]
    cloudwatch_log_group_retention_in_days = var.control_plane_log_retention_days

    kms_key_deletion_window_in_days = 30
    enable_kms_key_rotation         = true
    kms_key_administrators          = [local.terraform_admin_arn, local.terraform_apply_arn]
  }

  system_node_group = {
    ami_type       = "AL2023_x86_64_STANDARD"
    instance_types = var.system_node_group.instance_types
    min_size       = var.system_node_group.min_size
    max_size       = var.system_node_group.max_size
    desired_size   = var.system_node_group.desired_size

    # Pods cannot reach IMDS with hop limit 1; the EBS CSI node plugin reads instance data from Kubernetes instead.
    metadata_options = {
      http_endpoint               = "enabled"
      http_tokens                 = "required"
      http_put_response_hop_limit = 1
    }

    labels = {
      node-role = "system"
    }

    # Nodes are reached only through Session Manager.
    iam_role_additional_policies = {
      ssm = "arn:${local.partition}:iam::aws:policy/AmazonSSMManagedInstanceCore"
    }
  }

  # EC2NodeClass selects the node security group by this tag.
  node_security_group_tags = {
    "karpenter.sh/discovery" = var.cluster_name
  }

  karpenter = {
    namespace                       = "karpenter"
    service_account                 = "karpenter"
    create_pod_identity_association = true
    create_access_entry             = true
    access_entry_type               = "EC2_LINUX"

    # The submodule already attaches the worker node, CNI and ECR pull-only policies.
    node_iam_role_additional_policies = {
      ssm = "arn:${local.partition}:iam::aws:policy/AmazonSSMManagedInstanceCore"
    }
  }

  admin_access_policy = {
    cluster_admin = {
      policy_arn   = "arn:${local.partition}:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
      access_scope = { type = "cluster" }
    }
  }
}

# Role only; the Pod Identity association is created by the add-on.
module "ebs_csi_pod_identity" {
  source  = "terraform-aws-modules/eks-pod-identity/aws"
  version = "2.12.0"

  name                      = "${var.cluster_name}-ebs-csi"
  attach_aws_ebs_csi_policy = true
}

module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "21.30.2"

  name               = var.cluster_name
  kubernetes_version = var.kubernetes_version

  vpc_id     = data.aws_ssm_parameter.vpc_id.insecure_value
  subnet_ids = jsondecode(data.aws_ssm_parameter.private_subnet_ids.insecure_value)

  authentication_mode                      = local.cluster.authentication_mode
  enable_cluster_creator_admin_permissions = local.cluster.enable_cluster_creator_admin_permissions

  access_entries = {
    terraform-admin = {
      principal_arn       = local.terraform_admin_arn
      policy_associations = local.admin_access_policy
    }
    terraform-apply = {
      principal_arn       = local.terraform_apply_arn
      policy_associations = local.admin_access_policy
    }
  }

  endpoint_private_access      = local.cluster.endpoint_private_access
  endpoint_public_access       = local.cluster.endpoint_public_access
  endpoint_public_access_cidrs = local.cluster.endpoint_public_access_cidrs

  enabled_log_types                      = local.cluster.enabled_log_types
  cloudwatch_log_group_retention_in_days = local.cluster.cloudwatch_log_group_retention_in_days

  kms_key_deletion_window_in_days = local.cluster.kms_key_deletion_window_in_days
  enable_kms_key_rotation         = local.cluster.enable_kms_key_rotation
  kms_key_administrators          = local.cluster.kms_key_administrators

  addons = {
    vpc-cni = {
      addon_version  = var.addon_versions.vpc_cni
      before_compute = true
      configuration_values = jsonencode({
        enableNetworkPolicy = "true"
      })
    }
    eks-pod-identity-agent = {
      addon_version  = var.addon_versions.eks_pod_identity_agent
      before_compute = true
    }
    kube-proxy = {
      addon_version = var.addon_versions.kube_proxy
    }
    coredns = {
      addon_version = var.addon_versions.coredns
    }
    aws-ebs-csi-driver = {
      addon_version = var.addon_versions.aws_ebs_csi_driver
      configuration_values = jsonencode({
        node = {
          metadataSources = "kubernetes"
        }
      })
      pod_identity_association = [{
        role_arn        = module.ebs_csi_pod_identity.iam_role_arn
        service_account = "ebs-csi-controller-sa"
      }]
    }
  }

  node_security_group_tags = local.node_security_group_tags

  eks_managed_node_groups = {
    system = local.system_node_group
  }
}
