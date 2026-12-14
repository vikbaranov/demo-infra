setup() {
  cd "$BATS_TEST_DIRNAME/.."
}

@test "shared layer: state key, backend, var-files" {
  run make -s plan LAYER=00-bootstrap DRY_RUN=1
  [ "$status" -eq 0 ]
  [[ "$output" == *"-backend-config=key=shared/00-bootstrap.tfstate"* ]]
  [[ "$output" == *"envs/shared/backend.hcl"* ]]
  [[ "$output" == *"-var-file=$PWD/envs/shared/shared.tfvars"* ]]
  [[ "$output" == *"-var=layer=00-bootstrap"* ]]
}
@test "regional layer: key and optional layer tfvars skipped when absent" {
  run make -s plan ENV=staging LAYER=50-edge DRY_RUN=1
  [ "$status" -eq 0 ]
  [[ "$output" == *"key=staging/us-east-1/50-edge.tfstate"* ]]
  [[ "$output" == *"envs/staging/us-east-1/env.tfvars"* ]]
  [[ "$output" != *"edge.tfvars"* ]]
}
@test "edge layer: dev key and edge tfvars" {
  run make -s plan ENV=dev LAYER=50-edge DRY_RUN=1
  [ "$status" -eq 0 ]
  [[ "$output" == *"key=dev/us-east-1/50-edge.tfstate"* ]]
  [[ "$output" == *"-var-file=$PWD/envs/dev/us-east-1/edge.tfvars"* ]]
}
@test "regional layer: layer tfvars included when present" {
  run make -s plan ENV=dev LAYER=10-network DRY_RUN=1
  [ "$status" -eq 0 ]
  [[ "$output" == *"key=dev/us-east-1/10-network.tfstate"* ]]
  [[ "$output" == *"-var-file=$PWD/envs/dev/us-east-1/network.tfvars"* ]]
}
@test "cluster layer requires CLUSTER" {
  run make -s plan ENV=dev LAYER=20-eks DRY_RUN=1
  [ "$status" -ne 0 ]; [[ "$output" == *"CLUSTER= is required for layer 20-eks"* ]]
}
@test "cluster layer: per-cluster key, tfvars and TF_DATA_DIR" {
  run make -s plan ENV=dev LAYER=20-eks CLUSTER=dev-shared DRY_RUN=1
  [ "$status" -eq 0 ]
  [[ "$output" == *"key=dev/us-east-1/20-eks/dev-shared.tfstate"* ]]
  [[ "$output" == *"clusters/dev-shared.tfvars"* ]]
  [[ "$output" == *"TF_DATA_DIR=$PWD/.terraform-data/dev/us-east-1/20-eks/dev-shared"* ]]
}
@test "CLUSTER on non-cluster layer fails"     { run make -s plan ENV=dev LAYER=10-network CLUSTER=x DRY_RUN=1; [ "$status" -ne 0 ]; }
@test "unknown layer fails"                    { run make -s plan ENV=dev LAYER=99-foo DRY_RUN=1; [ "$status" -ne 0 ]; [[ "$output" == *"unknown layer"* ]]; }
@test "regional layer without ENV fails"       { run make -s plan LAYER=10-network DRY_RUN=1; [ "$status" -ne 0 ]; }
@test "ENV=shared on regional layer fails"     { run make -s plan ENV=shared LAYER=10-network DRY_RUN=1; [ "$status" -ne 0 ]; }
@test "missing cluster tfvars fails"           { run make -s plan ENV=dev LAYER=20-eks CLUSTER=nope DRY_RUN=1; [ "$status" -ne 0 ]; [[ "$output" == *"clusters/nope.tfvars"* ]]; }
@test "no profile/assume_role in terraform code" { run grep -rnE '^\s*(profile|assume_role)\b' stacks envs; [ "$status" -eq 1 ]; }
@test "bootstrap layer: layer tfvars included" {
  run make -s plan LAYER=00-bootstrap DRY_RUN=1
  [ "$status" -eq 0 ]
  [[ "$output" == *"-var-file=$PWD/envs/shared/bootstrap.tfvars"* ]]
}
@test "test target runs terraform test for stacks with tests" {
  run make -n test
  [ "$status" -eq 0 ]
  [[ "$output" == *"terraform -chdir=\$d test"* ]]
}
@test "shared layer: plan dry run works with the shared tfvars" {
  run make -s plan LAYER=01-shared DRY_RUN=1
  [ "$status" -eq 0 ]
  [[ "$output" == *"key=shared/01-shared.tfstate"* ]]
  [[ "$output" == *"-var-file=$PWD/envs/shared/shared.tfvars"* ]]
}
@test "platform layer: per-cluster key and cluster tfvars only" {
  run make -s plan ENV=dev LAYER=40-platform CLUSTER=dev-shared DRY_RUN=1
  [ "$status" -eq 0 ]
  [[ "$output" == *"key=dev/us-east-1/40-platform/dev-shared.tfstate"* ]]
  [[ "$output" == *"-var-file=$PWD/envs/dev/us-east-1/clusters/dev-shared.tfvars"* ]]
  [[ "$output" != *"gitops.tfvars"* ]]
}
@test "gitops layer: per-cluster key, gitops and cluster tfvars" {
  run make -s plan ENV=dev LAYER=45-gitops CLUSTER=dev-shared DRY_RUN=1
  [ "$status" -eq 0 ]
  [[ "$output" == *"key=dev/us-east-1/45-gitops/dev-shared.tfstate"* ]]
  [[ "$output" == *"-var-file=$PWD/envs/dev/us-east-1/gitops.tfvars"* ]]
  [[ "$output" == *"-var-file=$PWD/envs/dev/us-east-1/clusters/dev-shared.tfvars"* ]]
}
@test "eks layer does not get the gitops tfvars" {
  run make -s plan ENV=dev LAYER=20-eks CLUSTER=dev-shared DRY_RUN=1
  [ "$status" -eq 0 ]
  [[ "$output" != *"gitops.tfvars"* ]]
}
@test "state passes TF_ARGS after init" {
  run make -s state ENV=dev LAYER=40-platform CLUSTER=dev-shared TF_ARGS=list DRY_RUN=1
  [ "$status" -eq 0 ]
  [[ "$output" == *"key=dev/us-east-1/40-platform/dev-shared.tfstate"* ]]
  [[ "$output" == *"state list"* ]]
}
