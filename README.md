# demo-infra

Terraform code for the RealWorld demo infrastructure on AWS (EKS + GitOps).

## Usage

```bash
export AWS_PROFILE=<profile>   # a profile that assumes the terraform-admin role
aws sts get-caller-identity   # expect assumed-role/terraform-admin
```

The AWS profile is passed only via `AWS_PROFILE`; the Terraform code uses neither `profile` nor `assume_role`.

```bash
# shared layer (account-wide: 00-bootstrap, 01-shared, 05-dns)
make plan LAYER=00-bootstrap
# regional layer
make plan ENV=dev LAYER=10-network
# cluster layer
make plan ENV=dev LAYER=20-eks CLUSTER=dev-shared
```

Parameters: `LAYER`, `ENV`, `REGION` (default `us-east-1`), `CLUSTER`, `DRY_RUN=1` (print commands only), `TF_ARGS` (e.g. `-auto-approve` for `apply`/`destroy`).
Helper targets: `make fmt`, `make validate`, `make lint`, `make test`.
