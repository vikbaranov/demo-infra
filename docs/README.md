# Documentation

Terraform code for the AWS infrastructure of the RealWorld demo: EKS, RDS and CloudFront.

## Explanation

- [How it works](explanation/how-it-works.md): layers, state, var files, SSM, CI roles, GitOps hand-off and edge.
- [Layers and the SSM contract](layers.md): layer dependencies and all SSM parameters.

## How-to guides

- [Bootstrap from scratch](how-to/bootstrap-from-scratch.md)
- [Add a cluster](how-to/add-cluster.md)
- [Add an environment](how-to/add-environment.md)
- [Tear down an environment](how-to/teardown.md)
- [Run the checks](how-to/run-checks.md)

## Reference

- [Makefile](reference/makefile.md): targets, variables, state keys and var files.
- [Input variables](reference/variables.md): input variables of each layer and their var files.
