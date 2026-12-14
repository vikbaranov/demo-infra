setup() {
  cd "$BATS_TEST_DIRNAME/.."
}

@test "account stack: state key and var files" {
  run make -s plan STACK=account/0-bootstrap DRY_RUN=1
  [ "$status" -eq 0 ]
  [[ "$output" == *"-backend-config=key=shared/bootstrap.tfstate"* ]]
  [[ "$output" == *"envs/shared/backend.hcl"* ]]
  [[ "$output" == *"-var-file=$PWD/envs/shared/shared.tfvars"* ]]
  [[ "$output" == *"-var-file=$PWD/envs/shared/bootstrap.tfvars"* ]]
  [[ "$output" == *"-var=stack=account/0-bootstrap"* ]]
}
@test "account stack ignores ENV from the environment" {
  ENV=dev run make -s plan STACK=account/1-shared DRY_RUN=1
  [ "$status" -eq 0 ]
  [[ "$output" == *"key=shared/shared.tfstate"* ]]
}
@test "env stack: state key" {
  run make -s plan STACK=env/1-network ENV=dev DRY_RUN=1
  [ "$status" -eq 0 ]
  [[ "$output" == *"key=dev/us-east-1/network.tfstate"* ]]
  [[ "$output" == *"-var-file=$PWD/envs/dev/us-east-1/env.tfvars"* ]]
  [[ "$output" == *"-var-file=$PWD/envs/dev/us-east-1/network.tfvars"* ]]
}
@test "env stack: optional tfvars skipped when absent" {
  run make -s plan STACK=env/2-edge ENV=staging DRY_RUN=1
  [ "$status" -eq 0 ]
  [[ "$output" == *"key=staging/us-east-1/edge.tfstate"* ]]
  [[ "$output" != *"edge.tfvars"* ]]
}
@test "cluster stack: state key and data dir" {
  run make -s plan STACK=cluster/2-eks ENV=dev CLUSTER=dev-shared DRY_RUN=1
  [ "$status" -eq 0 ]
  [[ "$output" == *"key=dev/us-east-1/eks/dev-shared.tfstate"* ]]
  [[ "$output" == *"clusters/dev-shared.tfvars"* ]]
  [[ "$output" == *"TF_DATA_DIR=$PWD/.terraform-data/dev/us-east-1/eks/dev-shared"* ]]
  [[ "$output" != *"gitops.tfvars"* ]]
}
@test "gitops stack: gitops and cluster tfvars" {
  run make -s plan STACK=cluster/4-gitops ENV=dev CLUSTER=dev-shared DRY_RUN=1
  [ "$status" -eq 0 ]
  [[ "$output" == *"key=dev/us-east-1/gitops/dev-shared.tfstate"* ]]
  [[ "$output" == *"-var-file=$PWD/envs/dev/us-east-1/gitops.tfvars"* ]]
  [[ "$output" == *"-var-file=$PWD/envs/dev/us-east-1/clusters/dev-shared.tfvars"* ]]
}
@test "STACK without scope fails"        { run make -s plan STACK=network ENV=dev DRY_RUN=1; [ "$status" -ne 0 ]; [[ "$output" == *"STACK must be <scope>/<level>-<name>"* ]]; }
@test "unknown stack fails"              { run make -s plan STACK=env/9-foo ENV=dev DRY_RUN=1; [ "$status" -ne 0 ]; [[ "$output" == *"unknown stack"* ]]; }
@test "env stack without ENV fails"      { run make -s plan STACK=env/1-network DRY_RUN=1; [ "$status" -ne 0 ]; }
@test "ENV=shared on env stack fails"    { run make -s plan STACK=env/1-network ENV=shared DRY_RUN=1; [ "$status" -ne 0 ]; }
@test "cluster stack requires CLUSTER"   { run make -s plan STACK=cluster/2-eks ENV=dev DRY_RUN=1; [ "$status" -ne 0 ]; [[ "$output" == *"CLUSTER= is required"* ]]; }
@test "CLUSTER on env stack fails"       { run make -s plan STACK=env/1-network ENV=dev CLUSTER=x DRY_RUN=1; [ "$status" -ne 0 ]; }
@test "account/1-shared: shared.tfvars passed once" {
  run make -s plan STACK=account/1-shared DRY_RUN=1
  [ "$status" -eq 0 ]
  [ "$(grep -o 'shared.tfvars' <<<"$output" | wc -l)" -eq 1 ]
}
@test "missing cluster tfvars fails"     { run make -s plan STACK=cluster/2-eks ENV=dev CLUSTER=nope DRY_RUN=1; [ "$status" -ne 0 ]; [[ "$output" == *"clusters/nope.tfvars"* ]]; }
@test "no profile/assume_role in terraform code" { run grep -rnE '^\s*(profile|assume_role)\b' stacks envs; [ "$status" -eq 1 ]; }
@test "state passes TF_ARGS after init" {
  run make -s state STACK=cluster/3-platform ENV=dev CLUSTER=dev-shared TF_ARGS=list DRY_RUN=1
  [ "$status" -eq 0 ]
  [[ "$output" == *"key=dev/us-east-1/platform/dev-shared.tfstate"* ]]
  [[ "$output" == *"state list"* ]]
}
@test "test target runs terraform test for stacks with tests" {
  run make -n test
  [ "$status" -eq 0 ]
  [[ "$output" == *"terraform -chdir=\$d test"* ]]
}
