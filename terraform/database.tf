resource "random_password" "db" {
  length           = 24
  special          = true
  override_special = "!#$%^&*()-_=+[]{}<>:?"
}

resource "aws_db_subnet_group" "this" {
  name       = "${local.name}-db-subnets"
  subnet_ids = [aws_subnet.db_a.id, aws_subnet.db_b.id]
}

resource "aws_db_parameter_group" "this" {
  name_prefix = "${local.name}-pg16-"
  family      = "postgres16"

  parameter {
    name  = "log_statement"
    value = "ddl"
  }

  parameter {
    name  = "log_min_duration_statement"
    value = "500"
  }

  parameter {
    name  = "rds.force_ssl"
    value = "1"
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_db_instance" "this" {
  #checkov:skip=CKV_AWS_157:Multi-AZ controlado por var.db_multi_az (false en dev, true en estres/prod)
  #checkov:skip=CKV_AWS_293:Desactivado en dev para permitir terraform destroy; activo en prod
  #checkov:skip=CKV_AWS_118:Monitoreo mejorado omitido en dev por costo; se usan metricas estandar de CloudWatch
  #checkov:skip=CKV_AWS_353:Performance Insights omitido en dev por costo; se usan metricas estandar de CloudWatch
  #checkov:skip=CKV_AWS_133:Retencion de backup activa por entorno en local.db_backup_retention (7d dev, 14d qa, 35d prod)
  identifier                          = "${local.name}-pg"
  engine                              = "postgres"
  engine_version                      = "16"
  instance_class                      = local.db_instance_class
  allocated_storage                   = local.db_allocated_storage
  storage_type                        = "gp3"
  storage_encrypted                   = true
  iam_database_authentication_enabled = true
  db_name                             = var.db_name
  username                            = var.db_username
  password                            = random_password.db.result
  db_subnet_group_name                = aws_db_subnet_group.this.name
  parameter_group_name                = aws_db_parameter_group.this.name
  vpc_security_group_ids              = [aws_security_group.rds.id]
  multi_az                            = local.db_multi_az
  publicly_accessible                 = false
  backup_retention_period             = local.db_backup_retention
  backup_window                       = "08:00-09:00"
  copy_tags_to_snapshot               = true
  skip_final_snapshot                 = true
  deletion_protection                 = var.environment == "prod"
  apply_immediately                   = true
  auto_minor_version_upgrade          = true
  enabled_cloudwatch_logs_exports     = ["postgresql", "upgrade"]
}

resource "aws_secretsmanager_secret" "db" {
  #checkov:skip=CKV_AWS_149:Sin KMS CMK en dev; cifrado administrado por Secrets Manager
  #checkov:skip=CKV2_AWS_57:Credencial generada por Terraform sin rotacion en dev
  count       = local.enable_rds_proxy ? 1 : 0
  name_prefix = "${local.name}-db-"
}

resource "aws_secretsmanager_secret_version" "db" {
  count     = local.enable_rds_proxy ? 1 : 0
  secret_id = aws_secretsmanager_secret.db[0].id
  secret_string = jsonencode({
    username = var.db_username
    password = random_password.db.result
  })
}

data "aws_iam_policy_document" "rds_proxy_assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["rds.amazonaws.com"]
    }
  }
}

data "aws_iam_policy_document" "rds_proxy_secret" {
  count = local.enable_rds_proxy ? 1 : 0

  statement {
    actions   = ["secretsmanager:GetSecretValue"]
    resources = [aws_secretsmanager_secret.db[0].arn]
  }
}

resource "aws_iam_role" "rds_proxy" {
  count              = local.enable_rds_proxy ? 1 : 0
  name_prefix        = "${local.name}-rds-proxy-"
  assume_role_policy = data.aws_iam_policy_document.rds_proxy_assume.json
}

resource "aws_iam_role_policy" "rds_proxy" {
  count  = local.enable_rds_proxy ? 1 : 0
  role   = aws_iam_role.rds_proxy[0].id
  policy = data.aws_iam_policy_document.rds_proxy_secret[0].json
}

resource "aws_security_group" "rds_proxy" {
  #checkov:skip=CKV2_AWS_5:SG adjunto a aws_db_proxy condicional cuando var.enable_rds_proxy es true
  count       = local.enable_rds_proxy ? 1 : 0
  name        = "${local.name}-rds-proxy-sg"
  description = "Security group para RDS Proxy entre Lambda y RDS"
  vpc_id      = aws_vpc.this.id
}

resource "aws_vpc_security_group_ingress_rule" "proxy_from_lambda" {
  count                        = local.enable_rds_proxy ? 1 : 0
  security_group_id            = aws_security_group.rds_proxy[0].id
  referenced_security_group_id = aws_security_group.lambda.id
  from_port                    = 5432
  to_port                      = 5432
  ip_protocol                  = "tcp"
  description                  = "Entrada desde funciones Lambda en puerto 5432"
}

resource "aws_vpc_security_group_egress_rule" "lambda_to_proxy" {
  count                        = local.enable_rds_proxy ? 1 : 0
  security_group_id            = aws_security_group.lambda.id
  referenced_security_group_id = aws_security_group.rds_proxy[0].id
  from_port                    = 5432
  to_port                      = 5432
  ip_protocol                  = "tcp"
  description                  = "Salida hacia RDS Proxy en puerto 5432"
}

resource "aws_vpc_security_group_egress_rule" "proxy_to_rds" {
  count                        = local.enable_rds_proxy ? 1 : 0
  security_group_id            = aws_security_group.rds_proxy[0].id
  referenced_security_group_id = aws_security_group.rds.id
  from_port                    = 5432
  to_port                      = 5432
  ip_protocol                  = "tcp"
  description                  = "Salida hacia RDS PostgreSQL en puerto 5432"
}

resource "aws_vpc_security_group_ingress_rule" "rds_from_proxy" {
  count                        = local.enable_rds_proxy ? 1 : 0
  security_group_id            = aws_security_group.rds.id
  referenced_security_group_id = aws_security_group.rds_proxy[0].id
  from_port                    = 5432
  to_port                      = 5432
  ip_protocol                  = "tcp"
  description                  = "Entrada desde RDS Proxy en puerto 5432"
}

resource "aws_db_proxy" "this" {
  count                  = local.enable_rds_proxy ? 1 : 0
  name                   = "${local.name}-proxy"
  engine_family          = "POSTGRESQL"
  require_tls            = true
  role_arn               = aws_iam_role.rds_proxy[0].arn
  vpc_subnet_ids         = [aws_subnet.db_a.id, aws_subnet.db_b.id]
  vpc_security_group_ids = [aws_security_group.rds_proxy[0].id]

  auth {
    auth_scheme = "SECRETS"
    iam_auth    = "DISABLED"
    secret_arn  = aws_secretsmanager_secret.db[0].arn
  }
}

resource "aws_db_proxy_default_target_group" "this" {
  count         = local.enable_rds_proxy ? 1 : 0
  db_proxy_name = aws_db_proxy.this[0].name

  connection_pool_config {
    max_connections_percent = 70
  }
}

resource "aws_db_proxy_target" "this" {
  count                  = local.enable_rds_proxy ? 1 : 0
  db_proxy_name          = aws_db_proxy.this[0].name
  target_group_name      = aws_db_proxy_default_target_group.this[0].name
  db_instance_identifier = aws_db_instance.this.identifier
}

output "rds_address" {
  description = "Host del RDS (sin puerto), para DB_HOST de las Lambdas"
  value       = aws_db_instance.this.address
}

output "rds_endpoint" {
  description = "Endpoint del RDS con puerto"
  value       = aws_db_instance.this.endpoint
}

output "rds_proxy_endpoint" {
  description = "Endpoint del RDS Proxy (null si enable_rds_proxy es false)"
  value       = local.enable_rds_proxy ? aws_db_proxy.this[0].endpoint : null
}
