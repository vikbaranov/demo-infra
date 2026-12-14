resource "aws_security_group" "alb" {
  name_prefix = "${var.env}-api-"
  description = "Backend load balancer of ${var.env}"
  vpc_id      = local.vpc_id

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_vpc_security_group_ingress_rule" "alb_from_cloudfront" {
  security_group_id = aws_security_group.alb.id
  description       = "HTTP from CloudFront"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
  prefix_list_id    = data.aws_ec2_managed_prefix_list.cloudfront.id
}

resource "aws_vpc_security_group_egress_rule" "alb_to_backend" {
  security_group_id = aws_security_group.alb.id
  description       = "Backend port to the VPC"
  ip_protocol       = "tcp"
  from_port         = var.backend.port
  to_port           = var.backend.port
  cidr_ipv4         = local.vpc_cidr
}

resource "aws_lb" "api" {
  name                       = "${var.env}-api"
  internal                   = false
  load_balancer_type         = "application"
  subnets                    = local.public_subnet_ids
  security_groups            = [aws_security_group.alb.id]
  drop_invalid_header_fields = true
}

# Pods register their IPs in this target group; the cluster does not create it.
resource "aws_lb_target_group" "backend" {
  name        = "${var.env}-${var.backend.name}"
  vpc_id      = local.vpc_id
  target_type = "ip"
  protocol    = "HTTP"
  port        = var.backend.port

  health_check {
    path = var.backend.health_check_path
  }
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.api.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.backend.arn
  }
}
