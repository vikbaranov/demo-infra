# Run the checks

This guide runs the local checks of the repository. The checks do not need AWS credentials. `make validate`, `make lint` and `make test` download providers and modules, so they need internet access.

## Tools

| Tool | Used by |
|---|---|
| Terraform 1.11 or later | `make fmt`, `make validate`, `make test` |
| TFLint | `make lint` |
| bats | `make test` |

## Procedure

1. Format all Terraform files:

   ```sh
   make fmt
   ```

2. Check the format and validate each layer:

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

5. Make sure that a `make` command has the correct state key and var files. Add `DRY_RUN=1`:

   ```sh
   make plan LAYER=20-eks ENV=dev CLUSTER=dev-shared DRY_RUN=1
   ```

## What each check does

| Command | Action |
|---|---|
| `make fmt` | Runs `terraform fmt -recursive`. It changes files. |
| `make validate` | Runs `terraform fmt -check -recursive`. Then it runs `terraform init -backend=false` and `terraform validate` in each `stacks/*/` directory. |
| `make lint` | Runs `tflint --init` and `tflint --recursive` with the `terraform` recommended preset and the `aws` ruleset. |
| `make test` | Runs `bats tests`. Then it runs `terraform test` in each layer that has a `tests/` directory. |
| `DRY_RUN=1` | Prints the `terraform init`, `plan`, `apply` or `destroy` commands and does not run them. |

## Tests

- `tests/makefile.bats` tests the `Makefile`: state keys, backend files, var files, `TF_DATA_DIR` and the error messages. It also checks that no file in `stacks/` or `envs/` sets `profile` or `assume_role`.
- `stacks/<layer>/tests/*.tftest.hcl` are Terraform tests. They use `mock_provider` and `command = plan`. They create no resources.

`make validate` and `make test` keep their Terraform data in `.terraform-data/validate/<layer>`. Git ignores `.terraform-data/`.
