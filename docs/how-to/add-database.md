# Add a database

This guide adds a PostgreSQL instance to an environment that already exists. `env/2-data` creates the instance. `cluster/3-platform` of each cluster then lets the nodes connect to it.

## Before you start

- The stacks `env/1-network` and `env/2-data` exist.
- Today CI has jobs only for `dev`. For another environment, apply the stacks from a workstation.

## Procedure

1. Open `envs/<env>/<region>/data.tfvars`.
2. In the map `databases`, add an entry with the key `<db>`. Copy an existing entry. The key must match `^[a-z][a-z0-9-]*$`.
3. Set the attributes of the new entry. See [Input variables](../reference/variables.md#env2-data).
4. Open a pull request with this change.
5. Make sure that the check `<env> (data)` shows the plan of the new RDS instance `<env>-<db>`. The check `<env> (<cluster>)` shows no new rule, because the parameters of the new database do not exist.
6. Merge the pull request. CI applies the stacks in this order:
   1. `env/2-data`.
   2. `cluster/3-platform` of each cluster. It creates the security-group rule for the new database.

To add the database from a workstation, apply the stacks with `make` in the same order. Apply `cluster/3-platform` for each cluster of the environment:

```sh
make apply STACK=env/2-data ENV=<env>
make apply STACK=cluster/3-platform ENV=<env> CLUSTER=<cluster>
```

`cluster/3-platform` reads the databases from SSM by path. Thus it creates the rule only at its next apply after `env/2-data`. See [A cluster changes no `env` stack](../explanation/how-it-works.md#a-cluster-changes-no-env-stack).

## Checks

1. Make sure that the RDS instance `<env>-<db>` has the status `available`:

   ```sh
   aws rds describe-db-instances --db-instance-identifier <env>-<db> --query 'DBInstances[0].DBInstanceStatus'
   ```

2. Make sure that the parameters of the database exist:

   ```sh
   aws ssm get-parameters-by-path --path /infra/<env>/<region>/data/<db>/
   ```

3. Make sure that the database security group `<env>-<db>-*` has an inbound rule `PostgreSQL from nodes of <cluster>`. Do this step for each cluster of the environment.

## What the application reads

The application gets the connection values from the parameters under `/infra/<env>/<region>/data/<db>/`. See [SSM parameters](../reference/ssm-parameters.md#env2-data).

| Value | Source |
|---|---|
| Host name | Parameter `<db>/db_address` |
| Port | Parameter `<db>/db_port` |
| Database name | Parameter `<db>/db_name` |
| Master user and password | The Secrets Manager secret that RDS manages. Its ARN is in the parameter `<db>/db_master_secret_arn`. |

- The `eso` role of each cluster can read these parameters and the master secret of each database `<env>-*`. See [IAM roles](../reference/iam-roles.md#pod-identity-roles).
- The parameter group of the instance sets `rds.force_ssl = 1`. Thus the application must connect with TLS.
- To give the values to the application, change the GitOps repository `demo-gitops`. See the documentation of that repository.
