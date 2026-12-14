# The frontend-deploy role is defined in account/0-bootstrap; each environment grants it access to its own edge.
resource "aws_iam_role_policy" "frontend_deploy" {
  name   = "edge-${var.env}-${var.site_name}"
  role   = data.aws_ssm_parameter.frontend_deploy_role_name.insecure_value
  policy = local.frontend_deploy_policy
}

locals {
  frontend_deploy_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "ListBucket"
        Effect   = "Allow"
        Action   = ["s3:ListBucket"]
        Resource = [aws_s3_bucket.frontend.arn]
      },
      {
        Sid      = "UploadObjects"
        Effect   = "Allow"
        Action   = ["s3:PutObject"]
        Resource = ["${aws_s3_bucket.frontend.arn}/*"]
      },
      {
        Sid      = "Invalidate"
        Effect   = "Allow"
        Action   = ["cloudfront:CreateInvalidation", "cloudfront:GetInvalidation"]
        Resource = [aws_cloudfront_distribution.this.arn]
      },
      {
        Sid      = "ReadEdgeParameters"
        Effect   = "Allow"
        Action   = ["ssm:GetParameter", "ssm:GetParameters"]
        Resource = ["arn:aws:ssm:${var.region}:${local.account_id}:parameter${local.ssm_prefix}/*"]
      },
    ]
  })
}
