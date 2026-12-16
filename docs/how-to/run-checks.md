# Run the checks

This guide runs the local checks of the repository. The checks do not need AWS credentials. `make validate`, `make lint` and `make test` download providers and modules, so they need internet access. CI runs `make validate`, `make lint`, `make test` and `trivy config` in each pull request. See [CI](../reference/ci.md#events).

## Tools

| Tool | Used by |
|---|---|
| Terraform 1.11 or later | `make fmt`, `make validate`, `make test` |
| TFLint | `make lint` |
| bats | `make test` |
| trivy | The `trivy config` command. CI uses version 0.76.2. |

## Procedure

1. Format all Terraform files:

   ```sh
   make fmt
   ```

2. Check the SSM reads and the format. Then validate each stack:

   ```sh
   make validate
   ```

3. Run TFLint with the rules in `.tflint.hcl`:

   ```sh
   make lint
   ```

4. Run the tests:

   ```sh
   make test
   ```

5. Scan the configuration with trivy. CI runs this command in each pull request:

   ```sh
   trivy config --exit-code 1 --severity HIGH,CRITICAL --skip-version-check --skip-dirs .terraform-data .
   ```

6. Make sure that a `make` command has the correct state key and var files. Add `DRY_RUN=1`:

   ```sh
   make plan STACK=cluster/2-eks ENV=dev CLUSTER=dev-shared DRY_RUN=1
   ```

## What each check does

| Command | Action |
|---|---|
| `make fmt` | Runs `terraform fmt -recursive`. It changes files. |
| `make validate` | Runs `scripts/check-stack-reads.sh`. Then it runs `terraform fmt -check -recursive`, and `terraform init -backend=false` and `terraform validate` in each `stacks/*/*/` directory. |
| `make lint` | Runs `tflint --init`. Then it runs `tflint --chdir=<stack>` in each stack with the `terraform` recommended preset and the `aws` ruleset. |
| `make test` | Runs `bats tests`. Then it runs `terraform test` in each stack that has a `tests/` directory. |
| `trivy config` | Scans the Terraform files. It fails if it finds a problem with the severity `HIGH` or `CRITICAL`. It does not scan `.terraform-data`. It ignores the findings in `.trivyignore`. |
| `DRY_RUN=1` | Prints the `terraform init`, `plan`, `apply` or `destroy` commands and does not run them. |

## Tests

- `scripts/check-stack-reads.sh` checks the SSM reads and the data sources of each stack. A stack must read only parameters of a lower level and of the same or a wider scope. A stack must not use a data source for a resource of another stack. See [Placement rules](../explanation/stack-placement.md#placement-rules).
- `tests/stack-reads.bats` tests the script with the fixtures in `tests/fixtures/stack-reads/`. It also checks that the stacks of this repository pass.
- `tests/makefile.bats` tests the `Makefile`: state keys, backend files, var files, `TF_DATA_DIR` and the error messages. It also checks that no file in `stacks/` or `envs/` sets `profile` or `assume_role`.
- `stacks/<scope>/<level>-<name>/tests/*.tftest.hcl` are Terraform tests. They use `mock_provider` and `command = plan`. They create no resources.

`make validate` and `make test` keep their Terraform data in `.terraform-data/validate/<scope>/<level>-<name>`. Git ignores `.terraform-data/`.
