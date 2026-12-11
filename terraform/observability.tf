# SNS - Alertas de Operaciones (RNF-28)
resource "aws_sns_topic" "alertas_ops" {
  #checkov:skip=CKV_AWS_26:Sin KMS CMK en dev
  name = "${local.name}-alertas-ops"
}

resource "aws_sns_topic_subscription" "alertas_ops_email" {
  topic_arn = aws_sns_topic.alertas_ops.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

# CloudWatch Alarms (Deteccion < 5 min - RNF-19, RNF-28)
resource "aws_cloudwatch_metric_alarm" "reservas_dlq" {
  alarm_name          = "${local.name}-reservas-dlq-messages"
  alarm_description   = "Alerta si hay mensajes fallidos en la DLQ FIFO de reservas"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  metric_name         = "ApproximateNumberOfMessagesVisible"
  namespace           = "AWS/SQS"
  period              = 60
  statistic           = "Maximum"
  threshold           = 0
  treat_missing_data  = "notBreaching"

  dimensions = {
    QueueName = aws_sqs_queue.reservas_dlq.name
  }

  alarm_actions = [aws_sns_topic.alertas_ops.arn]
  ok_actions    = [aws_sns_topic.alertas_ops.arn]
}

resource "aws_cloudwatch_metric_alarm" "notificaciones_dlq" {
  alarm_name          = "${local.name}-notificaciones-dlq-messages"
  alarm_description   = "Alerta si hay mensajes fallidos en la DLQ de notificaciones"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  metric_name         = "ApproximateNumberOfMessagesVisible"
  namespace           = "AWS/SQS"
  period              = 60
  statistic           = "Maximum"
  threshold           = 0
  treat_missing_data  = "notBreaching"

  dimensions = {
    QueueName = aws_sqs_queue.notificaciones_dlq.name
  }

  alarm_actions = [aws_sns_topic.alertas_ops.arn]
  ok_actions    = [aws_sns_topic.alertas_ops.arn]
}

resource "aws_cloudwatch_metric_alarm" "lambda_errors" {
  alarm_name          = "${local.name}-lambda-errors"
  alarm_description   = "Alerta ante errores en ejecuciones de funciones Lambda"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  metric_name         = "Errors"
  namespace           = "AWS/Lambda"
  period              = 60
  statistic           = "Sum"
  threshold           = 0
  treat_missing_data  = "notBreaching"

  alarm_actions = [aws_sns_topic.alertas_ops.arn]
  ok_actions    = [aws_sns_topic.alertas_ops.arn]
}

resource "aws_cloudwatch_metric_alarm" "apigw_5xx" {
  alarm_name          = "${local.name}-apigw-5xx"
  alarm_description   = "Alerta ante errores 5XX en API Gateway"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  metric_name         = "5XXError"
  namespace           = "AWS/ApiGateway"
  period              = 60
  statistic           = "Sum"
  threshold           = 0
  treat_missing_data  = "notBreaching"

  dimensions = {
    ApiName = aws_api_gateway_rest_api.this.name
    Stage   = aws_api_gateway_stage.this.stage_name
  }

  alarm_actions = [aws_sns_topic.alertas_ops.arn]
  ok_actions    = [aws_sns_topic.alertas_ops.arn]
}

resource "aws_cloudwatch_metric_alarm" "rds_cpu_high" {
  alarm_name          = "${local.name}-rds-cpu-high"
  alarm_description   = "Alerta si el uso de CPU en RDS PostgreSQL supera el 80%"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 2
  metric_name         = "CPUUtilization"
  namespace           = "AWS/RDS"
  period              = 60
  statistic           = "Average"
  threshold           = 80
  treat_missing_data  = "notBreaching"

  dimensions = {
    DBInstanceIdentifier = aws_db_instance.this.identifier
  }

  alarm_actions = [aws_sns_topic.alertas_ops.arn]
  ok_actions    = [aws_sns_topic.alertas_ops.arn]
}

# CloudWatch Dashboard (RNF-27)
resource "aws_cloudwatch_dashboard" "this" {
  dashboard_name = "${local.name}-dashboard"

  dashboard_body = jsonencode({
    widgets = [
      {
        type   = "metric"
        x      = 0
        y      = 0
        width  = 12
        height = 6
        properties = {
          title  = "API Gateway - Requests, 4XX y 5XX"
          region = var.aws_region
          stat   = "Sum"
          period = 60
          metrics = [
            ["AWS/ApiGateway", "Count", "ApiName", aws_api_gateway_rest_api.this.name, "Stage", aws_api_gateway_stage.this.stage_name],
            [".", "4XXError", ".", ".", ".", "."],
            [".", "5XXError", ".", ".", ".", "."]
          ]
        }
      },
      {
        type   = "metric"
        x      = 12
        y      = 0
        width  = 12
        height = 6
        properties = {
          title  = "SQS y DLQ - Mensajes Visibles"
          region = var.aws_region
          stat   = "Maximum"
          period = 60
          metrics = [
            ["AWS/SQS", "ApproximateNumberOfMessagesVisible", "QueueName", aws_sqs_queue.reservas.name],
            [".", ".", ".", aws_sqs_queue.reservas_dlq.name],
            [".", ".", ".", aws_sqs_queue.notificaciones.name],
            [".", ".", ".", aws_sqs_queue.notificaciones_dlq.name]
          ]
        }
      },
      {
        type   = "metric"
        x      = 0
        y      = 6
        width  = 12
        height = 6
        properties = {
          title  = "AWS Lambda - Invocaciones y Errores"
          region = var.aws_region
          stat   = "Sum"
          period = 60
          metrics = [
            ["AWS/Lambda", "Invocations"],
            [".", "Errors"],
            [".", "Throttles"]
          ]
        }
      },
      {
        type   = "metric"
        x      = 12
        y      = 6
        width  = 12
        height = 6
        properties = {
          title  = "RDS PostgreSQL - CPU y Conexiones"
          region = var.aws_region
          stat   = "Average"
          period = 60
          metrics = [
            ["AWS/RDS", "CPUUtilization", "DBInstanceIdentifier", aws_db_instance.this.identifier],
            [".", "DatabaseConnections", ".", "."]
          ]
        }
      }
    ]
  })
}

# AWS Backup - Respaldo diario de RDS (03:00 PET / 08:00 UTC, 35 dias - RNF-25)
resource "aws_backup_vault" "this" {
  #checkov:skip=CKV_AWS_166:Cifrado administrado por AWS Backup en dev
  name          = "${local.name}-backup-vault"
  force_destroy = var.environment != "prod"
}

resource "aws_backup_plan" "rds" {
  name = "${local.name}-rds-daily-backup"

  rule {
    rule_name         = "daily-rds-backup"
    target_vault_name = aws_backup_vault.this.name
    schedule          = "cron(0 8 * * ? *)"

    lifecycle {
      delete_after = local.backup_delete_after
    }
  }
}

resource "aws_backup_selection" "rds" {
  name         = "${local.name}-rds-selection"
  iam_role_arn = aws_iam_role.backup.arn
  plan_id      = aws_backup_plan.rds.id

  resources = [
    aws_db_instance.this.arn
  ]
}