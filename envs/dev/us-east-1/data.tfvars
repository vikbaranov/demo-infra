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

restore_check_image = "public.ecr.aws/docker/library/postgres:18.7-alpine@sha256:160c9d77c84f677c94b26bd4756374f9e5a482a2d225b727776e4d8ad864bf58"
