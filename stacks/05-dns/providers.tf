provider "aws" {
  region = var.region

  default_tags {
    tags = {
      env        = var.env
      layer      = var.layer
      managed-by = "terraform"
    }
  }
}

# The API token is read from CLOUDFLARE_API_TOKEN; it is never set in code.
provider "cloudflare" {}
