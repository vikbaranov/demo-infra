output "db_address" {
  description = "DNS address of the database instance, by database name."
  value       = { for k, db in module.db : k => db.db_instance_address }
}

output "db_port" {
  description = "Port of the database instance, by database name."
  value       = { for k, db in module.db : k => db.db_instance_port }
}

output "db_name" {
  description = "Name of the initial database, by database name."
  value       = { for k, v in var.databases : k => v.db_name }
}

output "db_master_secret_arn" {
  description = "ARN of the Secrets Manager secret with the master user credentials, by database name."
  value       = { for k, db in module.db : k => db.db_instance_master_user_secret_arn }
}

output "db_security_group_id" {
  description = "ID of the database security group, by database name."
  value       = { for k, sg in aws_security_group.postgres : k => sg.id }
}
