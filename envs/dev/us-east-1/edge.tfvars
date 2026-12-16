price_class                        = "PriceClass_100"
noncurrent_version_expiration_days = 30
force_destroy                      = true
site_name                          = "web"
access_log_retention_days          = 7

backend = {
  name              = "backend"
  port              = 8080
  health_check_path = "/healthz"
}
