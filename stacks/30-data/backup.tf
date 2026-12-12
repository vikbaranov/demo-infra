resource "aws_backup_vault" "db" {
  name          = "${var.env}-postgres"
  force_destroy = var.backup_vault_force_destroy
}

resource "aws_backup_plan" "db" {
  name = "${var.env}-postgres-daily"

  rule {
    rule_name         = "daily"
    target_vault_name = aws_backup_vault.db.name
    schedule          = "cron(0 3 * * ? *)"

    lifecycle {
      delete_after = var.backup_vault_retention_days
    }
  }
}

data "aws_iam_policy_document" "backup_assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["backup.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "backup" {
  name_prefix        = "${var.env}-postgres-backup-"
  assume_role_policy = data.aws_iam_policy_document.backup_assume.json
}

resource "aws_iam_role_policy_attachment" "backup" {
  role       = aws_iam_role.backup.name
  policy_arn = "arn:${local.partition}:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForBackup"
}

resource "aws_backup_selection" "db" {
  name         = "${var.env}-postgres"
  plan_id      = aws_backup_plan.db.id
  iam_role_arn = aws_iam_role.backup.arn
  resources    = [module.db.db_instance_arn]
}
