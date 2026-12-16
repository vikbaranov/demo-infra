#!/usr/bin/env bash
# Print the addon_versions block for envs/<env>/<region>/clusters/<cluster>.tfvars.
# Usage: scripts/eks-addon-versions.sh <kubernetes_version>
# Picks the default version of each add-on for the given Kubernetes version. Writes no files.
set -euo pipefail

if [ "$#" -ne 1 ]; then
  echo "usage: $0 <kubernetes_version>" >&2
  exit 2
fi
k8s_version=$1

for tool in aws jq; do
  command -v "$tool" >/dev/null || {
    echo "$tool is required" >&2
    exit 1
  }
done

# tfvars key=EKS add-on name
addons=(
  coredns=coredns
  kube_proxy=kube-proxy
  vpc_cni=vpc-cni
  eks_pod_identity_agent=eks-pod-identity-agent
  aws_ebs_csi_driver=aws-ebs-csi-driver
  metrics_server=metrics-server
)

echo "addon_versions = {"
for entry in "${addons[@]}"; do
  key=${entry%%=*}
  name=${entry#*=}
  version=$(aws eks describe-addon-versions \
    --kubernetes-version "$k8s_version" --addon-name "$name" --output json |
    jq -r --arg v "$k8s_version" '[.addons[].addonVersions[] | select(any(.compatibilities[]; .clusterVersion == $v and .defaultVersion == true)) | .addonVersion] | first // empty')
  if [ -z "$version" ]; then
    echo "no default version of $name for Kubernetes $k8s_version" >&2
    exit 1
  fi
  printf '  %-22s = "%s"\n' "$key" "$version"
done
echo "}"
