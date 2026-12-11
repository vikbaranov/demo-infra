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
