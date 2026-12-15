# AWS Backup keeps its recovery points after the RDS instance is deleted. RDS deletes its own automated backups with the instance.
resource "aws_backup_vault" "this" {
  name = "${var.env}-data"
}

resource "aws_backup_plan" "this" {
  name = "${var.env}-data"

  rule {
    rule_name         = "daily"
    target_vault_name = aws_backup_vault.this.name
    schedule          = "cron(0 3 * * ? *)"

    lifecycle {
      delete_after = var.aws_backup_retention_days
    }
  }
}

resource "aws_iam_role" "backup" {
  name_prefix = "${var.env}-backup-"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "backup.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "backup" {
  role       = aws_iam_role.backup.name
  policy_arn = "arn:${data.aws_partition.current.partition}:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForBackup"
}

resource "aws_backup_selection" "this" {
  name         = "${var.env}-databases"
  plan_id      = aws_backup_plan.this.id
  iam_role_arn = aws_iam_role.backup.arn
  resources    = [for db in module.db : db.db_instance_arn]
}
