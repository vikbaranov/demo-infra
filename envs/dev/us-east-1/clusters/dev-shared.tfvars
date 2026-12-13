cluster_name = "dev-shared"

kubernetes_version = "1.37"

addon_versions = {
  coredns                = "v1.14.7-eksbuild.42"
  kube_proxy             = "v1.37.0-eksbuild.45"
  vpc_cni                = "v1.23.3-eksbuild.2"
  eks_pod_identity_agent = "v1.4.1-eksbuild.3"
  aws_ebs_csi_driver     = "v1.69.0-eksbuild.1"
}

cluster_admin_arns = ["arn:aws:iam::502321681138:user/terraform"]

admin_cidrs = ["78.30.141.122/32"]

system_node_group = {
  instance_types = ["t3.medium"]
  min_size       = 2
  max_size       = 4
  desired_size   = 3
}

control_plane_log_retention_days = 7
container_log_retention_days     = 7
