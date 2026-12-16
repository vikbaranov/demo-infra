mock_provider "aws" {
  # The VPC module builds the policies of the flow log role with this data source.
  mock_data "aws_iam_policy_document" {
    defaults = {
      json = "{}"
    }
  }

  # An apply checks the format of these ARNs.
  mock_resource "aws_iam_role" {
    defaults = {
      arn = "arn:aws:iam::123456789012:role/vpc-flow-log-role"
    }
  }

  mock_resource "aws_iam_policy" {
    defaults = {
      arn = "arn:aws:iam::123456789012:policy/vpc-flow-log-to-cloudwatch"
    }
  }

  mock_resource "aws_cloudwatch_log_group" {
    defaults = {
      arn = "arn:aws:logs:us-east-1:123456789012:log-group:/aws/vpc-flow-log/dev"
    }
  }
}

override_data {
  target = data.aws_availability_zones.available
  values = {
    names = ["us-east-1a", "us-east-1b"]
  }
}


variables {
  env                = "dev"
  region             = "us-east-1"
  stack              = "env/1-network"
  cidr               = "10.10.0.0/16"
  az_count           = 2
  single_nat_gateway = true

  flow_log_retention_days = 7
}

run "subnet_cidrs" {
  command = plan

  assert {
    condition     = jsonencode(output.azs) == jsonencode(["us-east-1a", "us-east-1b"])
    error_message = "Expected the first two availability zones."
  }

  assert {
    condition     = jsonencode(module.vpc.public_subnet_objects[*].cidr_block) == jsonencode(["10.10.0.0/24", "10.10.1.0/24"])
    error_message = "Public subnets must be 10.10.0.0/24 and 10.10.1.0/24."
  }

  assert {
    condition     = jsonencode(module.vpc.private_subnet_objects[*].cidr_block) == jsonencode(["10.10.32.0/19", "10.10.64.0/19"])
    error_message = "Private subnets must be 10.10.32.0/19 and 10.10.64.0/19."
  }

  assert {
    condition     = jsonencode(output.database_subnet_cidrs) == jsonencode(["10.10.10.0/24", "10.10.11.0/24"])
    error_message = "Database subnets must be 10.10.10.0/24 and 10.10.11.0/24."
  }
}

run "subnet_tags" {
  command = plan

  assert {
    condition = alltrue([
      for s in module.vpc.private_subnet_objects :
      s.tags["kubernetes.io/role/internal-elb"] == "1"
    ])
    error_message = "Private subnets must carry the internal ELB role tag."
  }

  assert {
    condition     = alltrue([for s in module.vpc.public_subnet_objects : s.tags["kubernetes.io/role/elb"] == "1"])
    error_message = "Public subnets must carry the ELB role tag."
  }

  assert {
    condition     = alltrue([for s in module.vpc.database_subnet_objects : !contains(keys(s.tags), "kubernetes.io/role/elb") && !contains(keys(s.tags), "kubernetes.io/role/internal-elb")])
    error_message = "Database subnets must not carry Kubernetes load balancer tags."
  }
}

run "database_routing" {
  command = plan

  # The VPC module creates default routes for database tables only through these
  # resources (IGW, NAT, IPv6 egress); none of them may exist.
  assert {
    condition     = length(module.vpc.database_route_table_ids) == 1
    error_message = "Expected a dedicated database route table."
  }

  assert {
    condition     = module.vpc.database_internet_gateway_route_id == null
    error_message = "Database route table must not have an internet gateway route."
  }

  assert {
    condition     = length(module.vpc.database_nat_gateway_route_ids) == 0
    error_message = "Database route table must not have a NAT gateway route."
  }

  assert {
    condition     = module.vpc.database_ipv6_egress_route_id == null
    error_message = "Database route table must not have an IPv6 egress route."
  }
}

run "s3_endpoint" {
  command = plan

  assert {
    condition     = aws_vpc_endpoint.s3.vpc_endpoint_type == "Gateway" && endswith(aws_vpc_endpoint.s3.service_name, ".s3")
    error_message = "S3 gateway endpoint is required."
  }
}

run "flow_log" {
  # Mocks give the ID only after an apply.
  command = apply

  assert {
    condition     = module.vpc.vpc_flow_log_id != null
    error_message = "The VPC must have a flow log."
  }
}

run "ssm_parameters" {
  command = plan

  assert {
    condition = toset(keys(aws_ssm_parameter.network)) == toset([
      "vpc_id", "vpc_cidr", "azs", "public_subnet_ids", "private_subnet_ids",
      "database_subnet_ids", "database_subnet_cidrs",
    ])
    error_message = "Unexpected set of SSM parameters."
  }

  assert {
    condition     = alltrue([for k, p in aws_ssm_parameter.network : p.name == "/infra/dev/us-east-1/network/${k}"])
    error_message = "SSM parameters must live under /infra/dev/us-east-1/network/."
  }

  assert {
    condition     = jsondecode(aws_ssm_parameter.network["database_subnet_cidrs"].value) == ["10.10.10.0/24", "10.10.11.0/24"]
    error_message = "database_subnet_cidrs must be a JSON-encoded list."
  }
}

run "invalid_cidr_rejected" {
  command = plan

  variables {
    cidr = "10.10.0.0/20"
  }

  expect_failures = [var.cidr]
}
