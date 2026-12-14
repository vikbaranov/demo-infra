provider "aws" {
  region = var.region

  default_tags {
    tags = {
      env        = var.env
      stack      = var.stack
      managed-by = "terraform"
    }
  }
}
