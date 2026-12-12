mock_provider "aws" {}
mock_provider "cloudflare" {}

# Known at plan time so the delegation records can be checked against it.
override_resource {
  target          = aws_route53_zone.this
  override_during = plan
  values = {
    name_servers = [
      "ns-1.awsdns-01.org",
      "ns-2.awsdns-02.net",
      "ns-3.awsdns-03.co.uk",
      "ns-4.awsdns-04.com",
    ]
  }
}

variables {
  env                = "shared"
  region             = "us-east-1"
  layer              = "05-dns"
  zone_name          = "aws.example.test"
  cloudflare_zone_id = "0123456789abcdef0123456789abcdef"
}

run "ns_delegation" {
  command = plan

  assert {
    condition     = length(cloudflare_dns_record.ns) == 4
    error_message = "Four NS records must delegate the zone."
  }

  assert {
    condition = alltrue([
      for i, r in cloudflare_dns_record.ns :
      r.type == "NS" && r.name == "aws.example.test" && r.ttl == 3600 &&
      r.zone_id == "0123456789abcdef0123456789abcdef" &&
      r.content == aws_route53_zone.this.name_servers[i]
    ])
    error_message = "Each NS record must point the zone name at one Route 53 name server."
  }

  assert {
    condition     = length(aws_route53_record.caa) == 0
    error_message = "CAA record must be absent by default."
  }

  assert {
    condition = (
      aws_ssm_parameter.dns["zone_name"].name == "/infra/shared/us-east-1/dns/zone_name" &&
      aws_ssm_parameter.dns["zone_id"].name == "/infra/shared/us-east-1/dns/zone_id"
    )
    error_message = "SSM parameters must be published under /infra/shared/us-east-1/dns/."
  }
}

run "caa_enabled" {
  command = plan

  variables {
    add_amazon_caa = true
  }

  assert {
    condition = (
      length(aws_route53_record.caa) == 1 &&
      aws_route53_record.caa[0].type == "CAA" &&
      aws_route53_record.caa[0].name == "aws.example.test" &&
      one(aws_route53_record.caa[0].records) == "0 issue \"amazon.com\""
    )
    error_message = "add_amazon_caa must create one CAA record allowing amazon.com."
  }
}

run "todo_cloudflare_zone_id_rejected" {
  command = plan

  variables {
    cloudflare_zone_id = "9de411cb69909d22d4390451f379dc7e"
  }

  expect_failures = [var.cloudflare_zone_id]
}

run "invalid_zone_name_rejected" {
  command = plan

  variables {
    zone_name = "Aws.Example.Test."
  }

  expect_failures = [var.zone_name]
}
