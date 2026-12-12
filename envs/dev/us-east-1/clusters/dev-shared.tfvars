cluster_name = "dev-shared"

# Latest Kubernetes version in EKS standard support.
kubernetes_version = "TODO_K8S_VERSION"

# Print real values with: scripts/eks-addon-versions.sh <kubernetes_version>
addon_versions = {
  coredns                = "TODO_COREDNS_VERSION"
  kube_proxy             = "TODO_KUBE_PROXY_VERSION"
  vpc_cni                = "TODO_VPC_CNI_VERSION"
  eks_pod_identity_agent = "TODO_POD_IDENTITY_AGENT_VERSION"
  aws_ebs_csi_driver     = "TODO_EBS_CSI_DRIVER_VERSION"
}

cluster_admin_arns = ["arn:aws:iam::502321681138:user/terraform"]

# CIDRs allowed to reach the public Kubernetes API endpoint.
admin_cidrs = ["TODO_ADMIN_CIDR"]

system_node_group = {
  instance_types = ["m7i.large"]
  min_size       = 2
  max_size       = 3
  desired_size   = 2
}

control_plane_log_retention_days = 7
