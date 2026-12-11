locals {
  db_host = local.enable_rds_proxy ? aws_db_proxy.this[0].endpoint : aws_db_instance.this.address

  lambda_db_env = {
    DB_HOST     = local.db_host
    DB_PORT     = tostring(aws_db_instance.this.port)
    DB_NAME     = var.db_name
    DB_USER     = var.db_username
    DB_PASSWORD = random_password.db.result
  }

  lambda_vpc_subnets = [aws_subnet.app_a.id, aws_subnet.app_b.id]
}

resource "aws_cloudwatch_log_group" "disponibilidad" {
  #checkov:skip=CKV_AWS_338:Retencion de 30 dias en dev por costo
  #checkov:skip=CKV_AWS_158:Sin KMS CMK en dev; cifrado administrado por CloudWatch Logs
  name              = "/aws/lambda/${local.name}-disponibilidad"
  retention_in_days = local.log_retention_days
  tags              = local.common_tags
}

resource "aws_cloudwatch_log_group" "registrar" {
  #checkov:skip=CKV_AWS_338:Retencion de 30 dias en dev por costo
  #checkov:skip=CKV_AWS_158:Sin KMS CMK en dev; cifrado administrado por CloudWatch Logs
  name              = "/aws/lambda/${local.name}-registrar"
  retention_in_days = local.log_retention_days
  tags              = local.common_tags
}

resource "aws_cloudwatch_log_group" "confirmar" {
  #checkov:skip=CKV_AWS_338:Retencion de 30 dias en dev por costo
  #checkov:skip=CKV_AWS_158:Sin KMS CMK en dev; cifrado administrado por CloudWatch Logs
  name              = "/aws/lambda/${local.name}-confirmar"
  retention_in_days = local.log_retention_days
  tags              = local.common_tags
}

resource "aws_cloudwatch_log_group" "expirar" {
  #checkov:skip=CKV_AWS_338:Retencion de 30 dias en dev por costo
  #checkov:skip=CKV_AWS_158:Sin KMS CMK en dev; cifrado administrado por CloudWatch Logs
  name              = "/aws/lambda/${local.name}-expirar"
  retention_in_days = local.log_retention_days
  tags              = local.common_tags
}

resource "aws_cloudwatch_log_group" "db_init" {
  #checkov:skip=CKV_AWS_338:Retencion de 30 dias en dev por costo
  #checkov:skip=CKV_AWS_158:Sin KMS CMK en dev; cifrado administrado por CloudWatch Logs
  name              = "/aws/lambda/${local.name}-db-init"
  retention_in_days = local.log_retention_days
  tags              = local.common_tags
}

resource "aws_cloudwatch_log_group" "pagos" {
  #checkov:skip=CKV_AWS_338:Retencion de 30 dias en dev por costo
  #checkov:skip=CKV_AWS_158:Sin KMS CMK en dev; cifrado administrado por CloudWatch Logs
  name              = "/aws/lambda/${local.name}-pagos"
  retention_in_days = local.log_retention_days
  tags              = local.common_tags
}

resource "aws_cloudwatch_log_group" "notificaciones" {
  #checkov:skip=CKV_AWS_338:Retencion de 30 dias en dev por costo
  #checkov:skip=CKV_AWS_158:Sin KMS CMK en dev; cifrado administrado por CloudWatch Logs
  name              = "/aws/lambda/${local.name}-notificaciones"
  retention_in_days = local.log_retention_days
  tags              = local.common_tags
}

resource "aws_lambda_function" "disponibilidad" {
  #checkov:skip=CKV_AWS_116:Invocacion sincrona desde API Gateway; no usa DLQ asincrona
  #checkov:skip=CKV_AWS_173:Sin KMS CMK en dev; cifrado administrado por AWS Lambda
  #checkov:skip=CKV_AWS_272:Code signing omitido en dev; artefactos generados en CI
  function_name = "${local.name}-disponibilidad"
  role          = aws_iam_role.lambda_disponibilidad.arn
  runtime       = var.lambda_runtime
  handler       = "handler.lambda_handler"
  timeout       = var.lambda_timeout_consulta
  memory_size   = local.lambda_memory_size

  filename         = "${path.module}/../build/disponibilidad.zip"
  source_code_hash = filebase64sha256("${path.module}/../build/disponibilidad.zip")

  reserved_concurrent_executions = var.lambda_reserved_concurrency

  vpc_config {
    subnet_ids         = local.lambda_vpc_subnets
    security_group_ids = [aws_security_group.lambda.id]
  }

  tracing_config {
    mode = "Active"
  }

  environment {
    variables = local.lambda_db_env
  }

  tags = local.common_tags

  depends_on = [aws_cloudwatch_log_group.disponibilidad]
}

resource "aws_lambda_function" "registrar" {
  #checkov:skip=CKV_AWS_116:Reintentos y DLQ gestionados en la cola SQS FIFO de reservas
  #checkov:skip=CKV_AWS_173:Sin KMS CMK en dev; cifrado administrado por AWS Lambda
  #checkov:skip=CKV_AWS_272:Code signing omitido en dev; artefactos generados en CI
  function_name = "${local.name}-registrar"
  role          = aws_iam_role.lambda_registrar.arn
  runtime       = var.lambda_runtime
  handler       = "handler.lambda_handler"
  timeout       = var.lambda_timeout
  memory_size   = local.lambda_memory_size

  filename         = "${path.module}/../build/registrar.zip"
  source_code_hash = filebase64sha256("${path.module}/../build/registrar.zip")

  reserved_concurrent_executions = var.lambda_reserved_concurrency

  vpc_config {
    subnet_ids         = local.lambda_vpc_subnets
    security_group_ids = [aws_security_group.lambda.id]
  }

  tracing_config {
    mode = "Active"
  }

  environment {
    variables = merge(local.lambda_db_env, {
      EVENT_BUS_NAME = aws_cloudwatch_event_bus.this.name
    })
  }

  tags = local.common_tags

  depends_on = [aws_cloudwatch_log_group.registrar]
}

resource "aws_lambda_function" "confirmar" {
  #checkov:skip=CKV_AWS_116:Reintentos gestionados por EventBridge y operacion idempotente
  #checkov:skip=CKV_AWS_173:Sin KMS CMK en dev; cifrado administrado por AWS Lambda
  #checkov:skip=CKV_AWS_272:Code signing omitido en dev; artefactos generados en CI
  function_name = "${local.name}-confirmar"
  role          = aws_iam_role.lambda_confirmar.arn
  runtime       = var.lambda_runtime
  handler       = "handler.lambda_handler"
  timeout       = var.lambda_timeout
  memory_size   = local.lambda_memory_size

  filename         = "${path.module}/../build/confirmar.zip"
  source_code_hash = filebase64sha256("${path.module}/../build/confirmar.zip")

  reserved_concurrent_executions = var.lambda_reserved_concurrency

  vpc_config {
    subnet_ids         = local.lambda_vpc_subnets
    security_group_ids = [aws_security_group.lambda.id]
  }

  tracing_config {
    mode = "Active"
  }

  environment {
    variables = merge(local.lambda_db_env, {
      EVENT_BUS_NAME = aws_cloudwatch_event_bus.this.name
    })
  }

  tags = local.common_tags

  depends_on = [aws_cloudwatch_log_group.confirmar]
}

resource "aws_lambda_function" "expirar" {
  #checkov:skip=CKV_AWS_116:Ejecucion periodica cada minuto; la siguiente corrida recupera pendientes
  #checkov:skip=CKV_AWS_173:Sin KMS CMK en dev; cifrado administrado por AWS Lambda
  #checkov:skip=CKV_AWS_272:Code signing omitido en dev; artefactos generados en CI
  function_name = "${local.name}-expirar"
  role          = aws_iam_role.lambda_expirar.arn
  runtime       = var.lambda_runtime
  handler       = "handler.lambda_handler"
  timeout       = 30
  memory_size   = local.lambda_memory_size

  filename         = "${path.module}/../build/expirar.zip"
  source_code_hash = filebase64sha256("${path.module}/../build/expirar.zip")

  reserved_concurrent_executions = var.lambda_reserved_concurrency

  vpc_config {
    subnet_ids         = local.lambda_vpc_subnets
    security_group_ids = [aws_security_group.lambda.id]
  }

  tracing_config {
    mode = "Active"
  }

  environment {
    variables = merge(local.lambda_db_env, {
      EVENT_BUS_NAME = aws_cloudwatch_event_bus.this.name
    })
  }

  tags = local.common_tags

  depends_on = [aws_cloudwatch_log_group.expirar]
}

resource "aws_lambda_function" "db_init" {
  #checkov:skip=CKV_AWS_116:Invocacion manual de inicializacion de esquema; no requiere DLQ
  #checkov:skip=CKV_AWS_173:Sin KMS CMK en dev; cifrado administrado por AWS Lambda
  #checkov:skip=CKV_AWS_272:Code signing omitido en dev; artefactos generados en CI
  function_name = "${local.name}-db-init"
  role          = aws_iam_role.lambda_db_init.arn
  runtime       = var.lambda_runtime
  handler       = "handler.lambda_handler"
  timeout       = 30
  memory_size   = local.lambda_memory_size

  filename         = "${path.module}/../build/db_init.zip"
  source_code_hash = filebase64sha256("${path.module}/../build/db_init.zip")

  reserved_concurrent_executions = var.lambda_reserved_concurrency

  vpc_config {
    subnet_ids         = local.lambda_vpc_subnets
    security_group_ids = [aws_security_group.lambda.id]
  }

  tracing_config {
    mode = "Active"
  }

  environment {
    variables = local.lambda_db_env
  }

  tags = local.common_tags

  depends_on = [aws_cloudwatch_log_group.db_init]
}

resource "aws_lambda_function" "pagos" {
  #checkov:skip=CKV_AWS_117:Corre fuera de VPC intencionalmente; no accede a RDS
  #checkov:skip=CKV_AWS_116:Invocacion sincrona desde API Gateway webhook; no usa DLQ
  #checkov:skip=CKV_AWS_173:Sin KMS CMK en dev; cifrado administrado por AWS Lambda
  #checkov:skip=CKV_AWS_272:Code signing omitido en dev; artefactos generados en CI
  function_name = "${local.name}-pagos"
  role          = aws_iam_role.lambda_pagos.arn
  runtime       = var.lambda_runtime
  handler       = "handler.lambda_handler"
  timeout       = 10
  memory_size   = local.lambda_memory_size

  filename         = "${path.module}/../build/pagos.zip"
  source_code_hash = filebase64sha256("${path.module}/../build/pagos.zip")

  reserved_concurrent_executions = var.lambda_reserved_concurrency

  tracing_config {
    mode = "Active"
  }

  environment {
    variables = {
      EVENT_BUS_NAME = aws_cloudwatch_event_bus.this.name
      WEBHOOK_SECRET = var.webhook_secret
    }
  }

  tags = local.common_tags

  depends_on = [aws_cloudwatch_log_group.pagos]
}

resource "aws_lambda_function" "notificaciones" {
  #checkov:skip=CKV_AWS_117:Corre fuera de VPC intencionalmente para acceder a SES sin NAT
  #checkov:skip=CKV_AWS_116:Reintentos y DLQ gestionados en la cola SQS de notificaciones
  #checkov:skip=CKV_AWS_173:Sin KMS CMK en dev; cifrado administrado por AWS Lambda
  #checkov:skip=CKV_AWS_272:Code signing omitido en dev; artefactos generados en CI
  function_name = "${local.name}-notificaciones"
  role          = aws_iam_role.lambda_notificaciones.arn
  runtime       = var.lambda_runtime
  handler       = "handler.lambda_handler"
  timeout       = var.lambda_timeout
  memory_size   = local.lambda_memory_size

  filename         = "${path.module}/../build/notificaciones.zip"
  source_code_hash = filebase64sha256("${path.module}/../build/notificaciones.zip")

  reserved_concurrent_executions = var.lambda_reserved_concurrency

  tracing_config {
    mode = "Active"
  }

  environment {
    variables = {
      SES_SENDER_EMAIL    = var.ses_sender_email
      SES_RECIPIENT_EMAIL = var.ses_recipient_email
    }
  }

  tags = local.common_tags

  depends_on = [aws_cloudwatch_log_group.notificaciones]
}

output "lambda_function_names" {
  value = {
    disponibilidad = aws_lambda_function.disponibilidad.function_name
    registrar      = aws_lambda_function.registrar.function_name
    confirmar      = aws_lambda_function.confirmar.function_name
    expirar        = aws_lambda_function.expirar.function_name
    db_init        = aws_lambda_function.db_init.function_name
    pagos          = aws_lambda_function.pagos.function_name
    notificaciones = aws_lambda_function.notificaciones.function_name
  }
}
