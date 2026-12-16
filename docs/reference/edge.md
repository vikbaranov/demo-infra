# Edge

This page lists the settings of the resources in `env/2-edge`: the load balancer, the target group and the CloudFront distribution. For the design, see [`env/2-edge` without a custom domain](../explanation/how-it-works.md#env2-edge-without-a-custom-domain) and [Terraform owns the load balancer](../explanation/how-it-works.md#terraform-owns-the-load-balancer).

`<site>` is the value of `site_name`. `<service>` is the value of `backend.name`. See [Input variables](variables.md#env2-edge).

## Load balancer and target group

| Resource | Setting |
|---|---|
| Load balancer `<env>-api` | Application, internet-facing, in the public subnets. It drops invalid header fields. |
| Security group `<env>-api-*` | Inbound TCP 80 only from the managed prefix list `com.amazonaws.global.cloudfront.origin-facing`. Outbound TCP on the service port to the CIDR of the VPC. |
| Target group `<env>-<service>` | Target type `ip`, protocol HTTP, port and health check path from the variable `backend`. |
| Listener | Port 80, protocol HTTP. It forwards to the target group. |

## CloudFront origins

The distribution uses its default domain, `<id>.cloudfront.net`, and the CloudFront default certificate.

| Path | Origin | Cache | Notes |
|---|---|---|---|
| Default (`*`) | S3 bucket `<site>-<env>-<region>-<account-id>` | `Managed-CachingOptimized` | Origin access control. The CloudFront Function `spa-fallback-<env>-<site>` sends all paths without a static file extension to `/index.html`. |
| `/api/*` | Load balancer | `Managed-CachingDisabled` | `Managed-AllViewerExceptHostHeader` origin request policy. All HTTP methods. |

- The viewer protocol policy is `redirect-to-https` for both paths.
- The API origin uses `origin_protocol_policy = "http-only"` on port 80.
- The distribution has no custom error responses.

## Access logs

CloudFront and the load balancer send their access logs to CloudWatch Logs in JSON format.

| Source | Log group | Region |
|---|---|---|
| CloudFront | `/aws/vendedlogs/<env>/cloudfront-access` | Always `us-east-1`. CloudFront supports log delivery only there. |
| Load balancer | `/aws/vendedlogs/<env>/alb-access` | The region of the stack |

- The variable `access_log_retention_days` sets the retention.

## Frontend deploy

The frontend CI reads `bucket_name` and `distribution_id` from the parameters `edge/sites/<site>/`. Then it uploads files and creates an invalidation with the `frontend-deploy` role. See [SSM parameters](ssm-parameters.md#env2-edge) and [IAM roles](iam-roles.md#permissions-of-the-ci-roles).
