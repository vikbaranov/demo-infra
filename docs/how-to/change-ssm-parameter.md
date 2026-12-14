# Change an SSM parameter

This guide adds, renames or removes an SSM parameter of a stack, and adds a reader. For the names, the format and the contract rules, see [SSM parameters](../reference/ssm-parameters.md).

In the commands, `<owner>` is the stack that writes the parameter and `<reader>` is a stack that reads it. Add `ENV=<env>` and `CLUSTER=<cluster>` when the scope of the stack needs them. If the region is not `us-east-1`, add `REGION=<region>` to each `make` command and `--region <region>` to each `aws` command. See [Makefile](../reference/makefile.md#scopes).

## Add a parameter

1. Open `ssm.tf` in the directory of the owner stack.
2. Add a key to `local.ssm_values`. Obey the [parameter names](../reference/ssm-parameters.md#parameter-names) and the [parameter format](../reference/ssm-parameters.md#parameter-format).
3. Run the checks:

   ```sh
   make validate
   ```

4. Apply the owner stack:

   ```sh
   make apply STACK=<owner>
   ```

5. Make sure that the parameter exists:

   ```sh
   aws ssm get-parameter --name <parameter-name>
   ```

6. Add the key to the table of the owner stack in [SSM parameters](../reference/ssm-parameters.md#parameters).

## Add a reader

1. Make sure that the reader obeys [placement rules](../explanation/stack-placement.md#placement-rules) 2 and 3.
2. In the reader stack, add a `data "aws_ssm_parameter"` block. Write the name as a string that starts with `/infra/`.
3. Read the value with the `insecure_value` attribute.
4. Make sure that the checks pass:

   ```sh
   make validate
   ```

5. Apply the reader stack:

   ```sh
   make apply STACK=<reader>
   ```

6. Add the reader to the "Readers" column in [SSM parameters](../reference/ssm-parameters.md#parameters).
7. If the reader did not read from the owner stack before, update the "Reads from" table and the diagram in [Stack placement](../explanation/stack-placement.md#dependencies).

## Rename a parameter

Do not rename the key in one step. A reader fails when the parameter that it reads by name does not exist.

1. Add the new key to `local.ssm_values` of the owner stack. Keep the old key.
2. Apply the owner stack:

   ```sh
   make apply STACK=<owner>
   ```

3. Change each reader to the new key. To find the readers, use the "Readers" column and this command:

   ```sh
   grep -rn '<old-key>' stacks/
   ```

4. Apply each reader stack:

   ```sh
   make apply STACK=<reader>
   ```

5. Make sure that no reader outside this repository uses the old key. The "Readers" column lists these readers, for example External Secrets and the frontend CI.
6. Remove the old key from `local.ssm_values` of the owner stack.
7. Apply the owner stack again.
8. Update the key in the tables in [SSM parameters](../reference/ssm-parameters.md#parameters).
9. Make sure that the checks pass:

   ```sh
   make validate
   ```

10. Make sure that the old parameter does not exist. The command must return `ParameterNotFound`:

    ```sh
    aws ssm get-parameter --name <old-parameter-name>
    ```

## Remove a parameter

1. Make sure that the "Readers" column of the parameter is empty in [SSM parameters](../reference/ssm-parameters.md#parameters).
2. Make sure that no stack reads the key:

   ```sh
   grep -rn '<key>' stacks/
   ```

   The command must show only the line in `ssm.tf` of the owner stack.

3. If a reader remains, remove the read from the reader stack. Then apply the reader stack.
4. Remove the key from `local.ssm_values` of the owner stack.
5. Apply the owner stack:

   ```sh
   make apply STACK=<owner>
   ```

6. Remove the key from the table of the owner stack in [SSM parameters](../reference/ssm-parameters.md#parameters).
7. Make sure that the checks pass:

   ```sh
   make validate
   ```

8. Make sure that the parameter does not exist. The command must return `ParameterNotFound`:

   ```sh
   aws ssm get-parameter --name <parameter-name>
   ```
