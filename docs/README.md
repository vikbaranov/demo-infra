# Documentation

Terraform code for the AWS infrastructure of the RealWorld demo: EKS, RDS and CloudFront.

## How-to guides

- [Bootstrap from scratch](how-to/bootstrap-from-scratch.md): create all stacks in an empty AWS account.
- [Add an environment](how-to/add-environment.md): add an environment with its own VPC, databases, clusters and edge.
- [Add a cluster](how-to/add-cluster.md): add an EKS cluster to an environment.
- [Remove a cluster](how-to/remove-cluster.md): remove one EKS cluster and keep the environment.
- [Add a database](how-to/add-database.md): add a PostgreSQL instance to an environment.
- [Create an application secret](how-to/create-app-secret.md): create, change or delete a secret that an application reads.
- [Change an SSM parameter](how-to/change-ssm-parameter.md): add, rename or remove a parameter, and add a reader.
- [Tear down an environment](how-to/teardown.md): destroy an environment and, as an option, the `account` stacks.
- [Run the checks](how-to/run-checks.md): run the format, validation, lint, test and scan commands.

## Reference

- [Makefile](reference/makefile.md): targets, variables, state keys, var files and error messages.
- [Input variables](reference/variables.md): input variables of each stack and their var files.
- [SSM parameters](reference/ssm-parameters.md): parameter names, format, parameters of each stack, readers, access and contract rules.
- [IAM roles](reference/iam-roles.md): CI roles, EKS access entries and Pod Identity roles.
- [Cluster Secret and Argo CD objects](reference/cluster-secret.md): objects of `cluster/4-gitops`, labels and annotations of the cluster Secret.
- [Edge](reference/edge.md): settings of the load balancer, the target group and the CloudFront distribution.
- [CI](reference/ci.md): jobs, check names, events, path filters and the decommission workflow.

## Explanation

- [How it works](explanation/how-it-works.md): the reasons for the scopes, the SSM contract, the roles, the GitOps hand-off, the edge design and the destroy order.
- [Stack placement](explanation/stack-placement.md): scopes and levels, placement rules, stacks, apply order and dependencies.
