data "aws_ssm_parameter" "x" {
  name = "/infra/${var.env}/${var.region}/edge/alb_arn"
}
