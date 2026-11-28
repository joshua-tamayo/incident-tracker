data "aws_caller_identity" "current" {}

resource "random_password" "db" {
  length  = 24
  special = false
}

resource "aws_ssm_parameter" "db_password" {
  name  = "/${var.project}/db_password"
  type  = "SecureString"
  value = random_password.db.result
}

resource "aws_ssm_parameter" "schema_sql" {
  name  = "/${var.project}/schema_sql"
  type  = "String"
  value = file("${path.module}/../../db/schema.sql")
}

resource "aws_iam_role_policy" "read_config" {
  name = "read-config"
  role = aws_iam_role.app_host.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid      = "ReadProjectParameters"
      Effect   = "Allow"
      Action   = "ssm:GetParameter"
      Resource = "arn:aws:ssm:${var.region}:${data.aws_caller_identity.current.account_id}:parameter/${var.project}/*"
    }]
  })
}
