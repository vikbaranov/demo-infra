# Create an application secret

This guide creates a Secrets Manager secret that an application reads through External Secrets. Terraform does not create these secrets. The owner of the application creates them.

## Before you start

- Your IAM identity can create secrets in the account.
- The name of the secret is `apps/<env>/<application>`, for example `apps/dev/backend`. The `eso` role of each cluster can read only the secrets with the prefix `apps/<env>/`. See [IAM roles](../reference/iam-roles.md#pod-identity-roles).
- The value is a JSON object. Each key is one secret value of the application.

## Procedure

1. Write the JSON object to a local file. Do not commit this file. For example, for the backend:

   ```json
   {"jwt_key": "<value>"}
   ```

2. Create the secret:

   ```sh
   aws secretsmanager create-secret --region <region> --name apps/<env>/<application> --secret-string file://<file>
   ```

3. Delete the local file.
4. In the GitOps repository `demo-gitops`, add the secret and its keys to the `externalSecret` values of the application.
5. Make sure that the `ExternalSecret` of the application has the status `SecretSynced`:

   ```sh
   kubectl get externalsecrets --all-namespaces
   ```

## Change a value

1. Write the new JSON object to a local file.
2. Set the value:

   ```sh
   aws secretsmanager put-secret-value --region <region> --secret-id apps/<env>/<application> --secret-string file://<file>
   ```

3. Delete the local file. External Secrets reads the new value at its next refresh.

## Delete a secret

1. Remove the secret from the values of the application in the GitOps repository.
2. Delete the secret:

   ```sh
   aws secretsmanager delete-secret --region <region> --secret-id apps/<env>/<application>
   ```

Secrets Manager keeps a deleted secret for 30 days. During this time, you cannot create a secret with the same name. To delete it immediately, add `--force-delete-without-recovery`.
