resource "aws_route53_zone" "this" {
  name = var.zone_name
}

# Delegates the zone from the parent zone in Cloudflare. Route 53 always
# assigns four name servers.
resource "cloudflare_dns_record" "ns" {
  count = 4

  zone_id = var.cloudflare_zone_id
  name    = var.zone_name
  type    = "NS"
  content = aws_route53_zone.this.name_servers[count.index]
  ttl     = 3600
}

resource "aws_route53_record" "caa" {
  count = var.add_amazon_caa ? 1 : 0

  zone_id = aws_route53_zone.this.zone_id
  name    = var.zone_name
  type    = "CAA"
  ttl     = 300
  records = ["0 issue \"amazon.com\""]
}
