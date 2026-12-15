aws_backup_retention_days = 35

databases = {
  realworld = {
    db_name          = "realworld"
    postgres_version = "18"
    instance_class   = "db.t4g.micro"
    multi_az         = false

    allocated_storage     = 20
    backup_retention_days = 7

    deletion_protection = false
    skip_final_snapshot = true

    log_min_duration_statement = 500
    log_retention_days         = 7
  }
}
