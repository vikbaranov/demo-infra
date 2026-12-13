# Used by .github/workflows/db-restore-check.yml: it restores the latest automated snapshot as
# restore-check-<env>-<run>, sets a fresh master password through the secret below and runs psql
# as a Fargate task in the private subnets.
locals {
  restore_check_name = "restore-check-${var.env}"

  restore_check_smoke_query = "SELECT count(*) AS users FROM users"

  restore_check_container = {
    name                   = "smoke"
    image                  = var.restore_check_image
    essential              = true
    user                   = "postgres"
    readonlyRootFilesystem = true
    command                = ["psql", "-v", "ON_ERROR_STOP=1", "-c", local.restore_check_smoke_query]
    environment = [
      { name = "PGSSLMODE", value = "require" },
      { name = "PGCONNECT_TIMEOUT", value = "10" },
    ]
    secrets = [
      { name = "PGPASSWORD", valueFrom = aws_secretsmanager_secret.restore_check.arn },
    ]
    logConfiguration = {
      logDriver = "awslogs"
      options = {
        awslogs-group         = aws_cloudwatch_log_group.restore_check.name
        awslogs-region        = var.region
        awslogs-stream-prefix = "smoke"
      }
    }
  }

  restore_check_execution_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = "secretsmanager:GetSecretValue"
        Resource = aws_secretsmanager_secret.restore_check.arn
      },
      {
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = "${aws_cloudwatch_log_group.restore_check.arn}:*"
      },
    ]
  })
}

resource "aws_ecs_cluster" "restore_check" {
  name = local.restore_check_name

  setting {
    name  = "containerInsights"
    value = "disabled"
  }
}

resource "aws_cloudwatch_log_group" "restore_check" {
  name              = "/ecs/${local.restore_check_name}"
  retention_in_days = var.log_retention_days
}

# Holds only the password of the temporary instance; the workflow overwrites it on every run.
resource "aws_secretsmanager_secret" "restore_check" {
  name                    = "restore-check/${var.env}"
  description             = "Master password of the temporary restore check instance."
  recovery_window_in_days = 0
}

resource "aws_iam_role" "restore_check_execution" {
  name = "${local.restore_check_name}-execution"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { Service = "ecs-tasks.amazonaws.com" }
    }]
  })
}

resource "aws_iam_role_policy" "restore_check_execution" {
  name   = "restore-check"
  role   = aws_iam_role.restore_check_execution.id
  policy = local.restore_check_execution_policy
}

resource "aws_ecs_task_definition" "restore_check" {
  family                   = local.restore_check_name
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = "256"
  memory                   = "512"
  execution_role_arn       = aws_iam_role.restore_check_execution.arn
  container_definitions    = jsonencode([local.restore_check_container])

  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = "X86_64"
  }
}

resource "aws_security_group" "restore_check_task" {
  name_prefix = "${local.restore_check_name}-task-"
  description = "Restore check smoke query task"
  vpc_id      = data.aws_ssm_parameter.vpc_id.insecure_value

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_security_group" "restore_check_db" {
  name_prefix = "${local.restore_check_name}-db-"
  description = "Temporary restore check database"
  vpc_id      = data.aws_ssm_parameter.vpc_id.insecure_value
  egress      = []

  lifecycle {
    create_before_destroy = true
  }
}

# Image pull, logs and Secrets Manager go through the NAT gateway.
resource "aws_vpc_security_group_egress_rule" "restore_check_https" {
  security_group_id = aws_security_group.restore_check_task.id
  description       = "HTTPS to AWS APIs and the image registry"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}

resource "aws_vpc_security_group_egress_rule" "restore_check_postgres" {
  security_group_id            = aws_security_group.restore_check_task.id
  description                  = "PostgreSQL to the temporary instance"
  referenced_security_group_id = aws_security_group.restore_check_db.id
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
}

resource "aws_vpc_security_group_ingress_rule" "restore_check_postgres" {
  security_group_id            = aws_security_group.restore_check_db.id
  description                  = "PostgreSQL from the smoke query task"
  referenced_security_group_id = aws_security_group.restore_check_task.id
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
}
