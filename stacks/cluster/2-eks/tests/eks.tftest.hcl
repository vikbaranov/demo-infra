# The mock defaults are also used by the data sources inside the EKS modules,
# which need syntactically valid ARNs and policy documents.
mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "123456789012"
      arn        = "arn:aws:iam::123456789012:user/terraform"
      user_id    = "AROAEXAMPLE:session"
    }
  }

  mock_data "aws_partition" {
    defaults = {
      partition  = "aws"
      dns_suffix = "amazonaws.com"
    }
  }

  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{\"Version\":\"2012-10-17\",\"Statement\":[]}"
    }
  }
}

override_data {
  target = data.aws_ssm_parameter.vpc_id
  values = {
    insecure_value = "vpc-0123456789abcdef0"
  }
}

override_data {
  target = data.aws_ssm_parameter.private_subnet_ids
  values = {
    insecure_value = "[\"subnet-a\",\"subnet-b\"]"
  }
}

override_data {
  target = data.aws_ssm_parameter.terraform_apply_role_arn
  values = {
    insecure_value = "arn:aws:iam::123456789012:role/terraform-apply"
  }
}

override_data {
  target = data.aws_ssm_parameter.terraform_plan_role_arn
  values = {
    insecure_value = "arn:aws:iam::123456789012:role/terraform-plan"
  }
}

variables {
  env                = "dev"
  region             = "us-east-1"
  stack              = "cluster/2-eks"
  cluster_name       = "dev-shared"
  kubernetes_version = "1.34"
  addon_versions = {
    coredns                = "v1.12.1-eksbuild.1"
    kube_proxy             = "v1.34.0-eksbuild.1"
    vpc_cni                = "v1.20.0-eksbuild.1"
    eks_pod_identity_agent = "v1.3.8-eksbuild.1"
    aws_ebs_csi_driver     = "v1.50.0-eksbuild.1"
    metrics_server         = "v0.8.0-eksbuild.1"
  }
  cluster_admin_arns = ["arn:aws:iam::123456789012:user/terraform"]
  system_node_group = {
    instance_types = ["t3.medium"]
    min_size       = 2
    max_size       = 3
    desired_size   = 2
  }
  control_plane_log_retention_days = 7
}

run "access_entries" {
  command = plan

  assert {
    condition     = local.cluster.authentication_mode == "API"
    error_message = "Cluster must use API authentication mode."
  }

  assert {
    condition     = local.cluster.enable_cluster_creator_admin_permissions == false
    error_message = "The cluster creator must not get an implicit access entry."
  }

  assert {
    condition = toset([for e in values(module.eks.access_entries) : e.principal_arn]) == toset([
      "arn:aws:iam::123456789012:user/terraform",
      "arn:aws:iam::123456789012:role/terraform-apply",
      "arn:aws:iam::123456789012:role/terraform-plan",
    ])
    error_message = "Expected one access entry for each cluster admin and for each CI role."
  }

  assert {
    condition = (
      local.access_entries["terraform"].policy_associations.cluster_admin.policy_arn == "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy" &&
      local.access_entries["ci-apply"].policy_associations.cluster_admin.policy_arn == "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy" &&
      local.access_entries["ci-plan"].policy_associations.admin_view.policy_arn == "arn:aws:eks::aws:cluster-access-policy/AmazonEKSAdminViewPolicy"
    )
    error_message = "Admins and the apply role must get AmazonEKSClusterAdminPolicy. The plan role must get AmazonEKSAdminViewPolicy."
  }

  assert {
    condition = alltrue([
      for a in values(module.eks.access_policy_associations) : a.access_scope[0].type == "cluster"
    ])
    error_message = "All access policies must have cluster scope."
  }
}

run "ci_role_in_cluster_admins_not_duplicated" {
  command = plan

  variables {
    cluster_admin_arns = [
      "arn:aws:iam::123456789012:user/terraform",
      "arn:aws:iam::123456789012:role/terraform-apply",
    ]
  }

  assert {
    condition     = length(local.access_entries) == 3
    error_message = "A CI role in cluster_admin_arns must not get a second access entry."
  }
}

run "endpoint_and_logging" {
  command = plan

  assert {
    condition     = jsonencode(local.cluster.endpoint_public_access_cidrs) == jsonencode(["0.0.0.0/0"])
    error_message = "The public endpoint must accept GitHub-hosted runners."
  }

  assert {
    condition     = local.cluster.endpoint_private_access == true && local.cluster.endpoint_public_access == true
    error_message = "Both private and public endpoints must be enabled."
  }

  assert {
    condition     = jsonencode(sort(local.cluster.enabled_log_types)) == jsonencode(["api", "audit", "authenticator"])
    error_message = "Control plane logs must be exactly api, audit and authenticator."
  }

  assert {
    condition     = local.cluster.cloudwatch_log_group_retention_in_days == 7
    error_message = "Log retention must come from control_plane_log_retention_days."
  }
}

run "secrets_encryption" {
  command = plan

  assert {
    condition     = local.cluster.kms_key_deletion_window_in_days == 30 && local.cluster.enable_kms_key_rotation == true
    error_message = "CMK needs a 30 day deletion window and rotation."
  }

  assert {
    condition = jsonencode(sort(local.cluster.kms_key_administrators)) == jsonencode([
      "arn:aws:iam::123456789012:role/terraform-apply",
      "arn:aws:iam::123456789012:user/terraform",
    ])
    error_message = "cluster_admin_arns and the terraform-apply role must administer the CMK."
  }
}

run "addons" {
  command = plan

  assert {
    condition = alltrue([
      module.eks.cluster_addons["coredns"].addon_version == "v1.12.1-eksbuild.1",
      module.eks.cluster_addons["kube-proxy"].addon_version == "v1.34.0-eksbuild.1",
      module.eks.cluster_addons["vpc-cni"].addon_version == "v1.20.0-eksbuild.1",
      module.eks.cluster_addons["eks-pod-identity-agent"].addon_version == "v1.3.8-eksbuild.1",
      module.eks.cluster_addons["aws-ebs-csi-driver"].addon_version == "v1.50.0-eksbuild.1",
      module.eks.cluster_addons["metrics-server"].addon_version == "v0.8.0-eksbuild.1",
    ]) && length(module.eks.cluster_addons) == 6
    error_message = "Exactly six add-ons with the versions from addon_versions are required."
  }

  assert {
    condition     = jsondecode(module.eks.cluster_addons["vpc-cni"].configuration_values).enableNetworkPolicy == "true"
    error_message = "vpc-cni must enable network policy enforcement."
  }

  assert {
    condition     = jsondecode(module.eks.cluster_addons["vpc-cni"].configuration_values).env.ENABLE_PREFIX_DELEGATION == "true"
    error_message = "vpc-cni must enable prefix delegation."
  }

  assert {
    condition     = jsondecode(module.eks.cluster_addons["aws-ebs-csi-driver"].configuration_values).node.metadataSources == "kubernetes"
    error_message = "aws-ebs-csi-driver node plugin must use the kubernetes metadata source."
  }

  assert {
    condition = alltrue([
      for a in module.eks.cluster_addons["aws-ebs-csi-driver"].pod_identity_association :
      a.service_account == "ebs-csi-controller-sa"
    ]) && length(module.eks.cluster_addons["aws-ebs-csi-driver"].pod_identity_association) == 1
    error_message = "aws-ebs-csi-driver must be bound to ebs-csi-controller-sa through Pod Identity."
  }
}

run "system_node_group" {
  command = plan

  assert {
    condition = alltrue([
      local.system_node_group.ami_type == "AL2023_x86_64_STANDARD",
      jsonencode(local.system_node_group.instance_types) == jsonencode(["t3.medium"]),
      local.system_node_group.min_size == 2,
      local.system_node_group.max_size == 3,
      local.system_node_group.desired_size == 2,
      local.system_node_group.labels["node-role"] == "system",
    ])
    error_message = "System node group must be AL2023 t3.medium 2/3/2 labelled node-role=system."
  }

  assert {
    condition = alltrue([
      local.system_node_group.metadata_options.http_tokens == "required",
      local.system_node_group.metadata_options.http_put_response_hop_limit == 1,
      local.system_node_group.metadata_options.http_endpoint == "enabled",
    ])
    error_message = "Nodes must require IMDSv2 with hop limit 1."
  }

  assert {
    condition     = endswith(local.system_node_group.iam_role_additional_policies["ssm"], "/AmazonSSMManagedInstanceCore")
    error_message = "Node role must carry AmazonSSMManagedInstanceCore."
  }
}

run "cluster_admin_arns_empty_rejected" {
  command = plan

  variables {
    cluster_admin_arns = []
  }

  expect_failures = [var.cluster_admin_arns]
}

run "cluster_admin_arns_non_iam_rejected" {
  command = plan

  variables {
    cluster_admin_arns = ["arn:aws:sts::123456789012:assumed-role/terraform-apply/session"]
  }

  expect_failures = [var.cluster_admin_arns]
}

run "large_instance_type_rejected" {
  command = plan

  variables {
    system_node_group = {
      instance_types = ["m7i.large"]
      min_size       = 2
      max_size       = 3
      desired_size   = 2
    }
  }

  expect_failures = [var.system_node_group]
}

run "todo_kubernetes_version_rejected" {
  command = plan

  variables {
    kubernetes_version = "TODO_K8S_VERSION"
  }

  expect_failures = [var.kubernetes_version]
}

run "todo_addon_version_rejected" {
  command = plan

  variables {
    addon_versions = {
      coredns                = "TODO_COREDNS_VERSION"
      kube_proxy             = "v1.34.0-eksbuild.1"
      vpc_cni                = "v1.20.0-eksbuild.1"
      eks_pod_identity_agent = "v1.3.8-eksbuild.1"
      aws_ebs_csi_driver     = "v1.50.0-eksbuild.1"
      metrics_server         = "v0.8.0-eksbuild.1"
    }
  }

  expect_failures = [var.addon_versions]
}

run "node_security_group_discovery_tag" {
  command = plan

  assert {
    condition     = local.node_security_group_tags["karpenter.sh/discovery"] == "dev-shared"
    error_message = "Node security group must carry karpenter.sh/discovery = <cluster>."
  }
}

run "karpenter_infrastructure" {
  command = plan

  assert {
    condition     = module.karpenter.namespace == "karpenter" && module.karpenter.service_account == "karpenter"
    error_message = "Karpenter Pod Identity must target karpenter/karpenter."
  }

  assert {
    condition     = module.karpenter.queue_name == "Karpenter-dev-shared"
    error_message = "Interruption queue must be named Karpenter-<cluster>."
  }

  assert {
    condition     = length(module.karpenter.event_rules) == 5
    error_message = "Expected the five interruption EventBridge rules."
  }

  assert {
    condition     = local.karpenter.create_pod_identity_association && local.karpenter.create_access_entry && local.karpenter.access_entry_type == "EC2_LINUX"
    error_message = "Pod Identity association and an EC2_LINUX node access entry must be created."
  }

  assert {
    condition     = local.karpenter.node_iam_role_additional_policies.ssm == "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
    error_message = "Karpenter nodes must get AmazonSSMManagedInstanceCore."
  }
}

run "ssm_exports" {
  command = plan

  assert {
    condition = toset(keys(aws_ssm_parameter.eks)) == toset([
      "cluster_name",
      "cluster_endpoint",
      "cluster_certificate_authority_data",
      "node_security_group_id",
      "cluster_security_group_id",
      "kms_key_arn",
      "karpenter_node_role_name",
      "karpenter_interruption_queue_name",
    ])
    error_message = "Expected exactly the eight documented SSM parameters."
  }

  assert {
    condition = alltrue([
      for k, p in aws_ssm_parameter.eks :
      p.name == "/infra/dev/us-east-1/eks/dev-shared/${k}"
    ])
    error_message = "SSM parameters must live under /infra/<env>/<region>/eks/<cluster>/<key>."
  }

  assert {
    condition     = aws_ssm_parameter.eks["cluster_name"].value == "dev-shared" && aws_ssm_parameter.eks["karpenter_interruption_queue_name"].value == "Karpenter-dev-shared"
    error_message = "Known SSM values must match the cluster and queue names."
  }
}
