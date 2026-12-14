setup() {
  cd "$BATS_TEST_DIRNAME/.."
}

@test "lower level read passes"            { run scripts/check-stack-reads.sh tests/fixtures/stack-reads/ok; [ "$status" -eq 0 ]; }
@test "same level read fails"              { run scripts/check-stack-reads.sh tests/fixtures/stack-reads/same-level; [ "$status" -eq 1 ]; [[ "$output" == *"level 2 is not lower than level 2"* ]]; }
@test "higher level read fails"            { run scripts/check-stack-reads.sh tests/fixtures/stack-reads/higher-level; [ "$status" -eq 1 ]; [[ "$output" == *"is not lower than level"* ]]; }
@test "env reads cluster fails"            { run scripts/check-stack-reads.sh tests/fixtures/stack-reads/narrower-scope; [ "$status" -eq 1 ]; [[ "$output" == *"scope cluster is narrower than env"* ]]; }
@test "by-path read of eks from env fails" { run scripts/check-stack-reads.sh tests/fixtures/stack-reads/by-path; [ "$status" -eq 1 ]; [[ "$output" == *"/eks/"*"cluster/2-eks"* ]]; }
@test "unknown parameter owner fails"      { run scripts/check-stack-reads.sh tests/fixtures/stack-reads/unknown-owner; [ "$status" -eq 1 ]; [[ "$output" == *"no stack owns this parameter"* ]]; }
@test "foreign data source fails"          { run scripts/check-stack-reads.sh tests/fixtures/stack-reads/data-source; [ "$status" -eq 1 ]; [[ "$output" == *"uses data source aws_lb"* ]]; }
@test "unresolvable parameter name fails"  { run scripts/check-stack-reads.sh tests/fixtures/stack-reads/unresolved; [ "$status" -eq 1 ]; [[ "$output" == *"env/2-data reads an SSM parameter with a name the check cannot resolve"* ]]; }
@test "repository stacks pass" { run scripts/check-stack-reads.sh; [ "$status" -eq 0 ]; }
