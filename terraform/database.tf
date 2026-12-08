resource "random_password" "db" {
  length           = 24
  special          = true
  override_special = "!#$%^&*()-_=+[]{}<>:?"
}

resource "aws_db_subnet_group" "this" {
  name       = "${local.name}-db-subnets"
  subnet_ids = [aws_subnet.db_a.id, aws_subnet.db_b.id]
}

resource "aws_db_instance" "this" {
  #checkov:skip=CKV_AWS_293:Desactivado en dev para permitir terraform destroy; activo en prod
  identifier                          = "${local.name}-pg"
  engine                              = "postgres"
  engine_version                      = "16"
  instance_class                      = var.db_instance_class
  allocated_storage                   = var.db_allocated_storage
  storage_type                        = "gp3"
  storage_encrypted                   = true
  iam_database_authentication_enabled = true
  db_name                             = var.db_name
  username                            = var.db_username
  password                            = random_password.db.result
  db_subnet_group_name                = aws_db_subnet_group.this.name
  vpc_security_group_ids              = [aws_security_group.rds.id]
  multi_az                            = var.db_multi_az
  publicly_accessible                 = false
  backup_retention_period             = 35
  backup_window                       = "08:00-09:00"
  skip_final_snapshot                 = true
  deletion_protection                 = var.environment == "prod"
  apply_immediately                   = true
  auto_minor_version_upgrade          = true
  enabled_cloudwatch_logs_exports     = ["postgresql", "upgrade"]
}

output "rds_address" {
  description = "Host del RDS (sin puerto), para DB_HOST de las Lambdas"
  value       = aws_db_instance.this.address
}

output "rds_endpoint" {
  description = "Endpoint del RDS con puerto"
  value       = aws_db_instance.this.endpoint
}
