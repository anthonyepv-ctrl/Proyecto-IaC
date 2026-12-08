data "aws_caller_identity" "current" {}

locals {
  account_id             = data.aws_caller_identity.current.account_id
  event_bus_arn          = "arn:aws:events:${var.aws_region}:${local.account_id}:event-bus/${local.event_bus_name}"
  sqs_reservas_arn       = "arn:aws:sqs:${var.aws_region}:${local.account_id}:${local.name}-reservas.fifo"
  sqs_notificaciones_arn = "arn:aws:sqs:${var.aws_region}:${local.account_id}:${local.name}-notificaciones"
  lambda_expirar_arn     = "arn:aws:lambda:${var.aws_region}:${local.account_id}:function:${local.name}-expirar"
  db_secret_arn          = "arn:aws:secretsmanager:${var.aws_region}:${local.account_id}:secret:${local.name}-db-*"
}

# --- Trust Policies ---

data "aws_iam_policy_document" "lambda_assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

data "aws_iam_policy_document" "apigw_assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["apigateway.amazonaws.com"]
    }
  }
}

data "aws_iam_policy_document" "scheduler_assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["scheduler.amazonaws.com"]
    }
  }
}

data "aws_iam_policy_document" "flow_logs_assume" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["vpc-flow-logs.amazonaws.com"]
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

# --- Rol compartido heredado (se mantiene hasta que PR #4 actualice lambda.tf) ---

resource "aws_iam_role" "lambda" {
  name               = "${local.name}-lambda-role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume.json
  tags               = local.common_tags
}

resource "aws_iam_role_policy_attachment" "lambda_vpc" {
  role       = aws_iam_role.lambda.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaVPCAccessExecutionRole"
}

resource "aws_iam_role_policy_attachment" "lambda_xray" {
  role       = aws_iam_role.lambda.name
  policy_arn = "arn:aws:iam::aws:policy/AWSXRayDaemonWriteAccess"
}

# --- Roles de minimo privilegio para las 7 Lambdas ---

resource "aws_iam_role" "lambda_disponibilidad" {
  name               = "${local.name}-lambda-disponibilidad-role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume.json
  tags               = local.common_tags
}

resource "aws_iam_role" "lambda_registrar" {
  name               = "${local.name}-lambda-registrar-role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume.json
  tags               = local.common_tags
}

resource "aws_iam_role" "lambda_confirmar" {
  name               = "${local.name}-lambda-confirmar-role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume.json
  tags               = local.common_tags
}

resource "aws_iam_role" "lambda_expirar" {
  name               = "${local.name}-lambda-expirar-role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume.json
  tags               = local.common_tags
}

resource "aws_iam_role" "lambda_db_init" {
  name               = "${local.name}-lambda-db-init-role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume.json
  tags               = local.common_tags
}

resource "aws_iam_role" "lambda_pagos" {
  name               = "${local.name}-lambda-pagos-role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume.json
  tags               = local.common_tags
}

resource "aws_iam_role" "lambda_notificaciones" {
  name               = "${local.name}-lambda-notificaciones-role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume.json
  tags               = local.common_tags
}

locals {
  vpc_lambda_roles = {
    disponibilidad = aws_iam_role.lambda_disponibilidad.name
    registrar      = aws_iam_role.lambda_registrar.name
    confirmar      = aws_iam_role.lambda_confirmar.name
    expirar        = aws_iam_role.lambda_expirar.name
    db_init        = aws_iam_role.lambda_db_init.name
  }

  public_lambda_roles = {
    pagos          = aws_iam_role.lambda_pagos.name
    notificaciones = aws_iam_role.lambda_notificaciones.name
  }

  all_lambda_roles = merge(local.vpc_lambda_roles, local.public_lambda_roles)
}

resource "aws_iam_role_policy_attachment" "vpc_lambda_exec" {
  for_each   = local.vpc_lambda_roles
  role       = each.value
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaVPCAccessExecutionRole"
}

resource "aws_iam_role_policy_attachment" "public_lambda_exec" {
  for_each   = local.public_lambda_roles
  role       = each.value
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_iam_role_policy_attachment" "all_lambda_xray" {
  for_each   = local.all_lambda_roles
  role       = each.value
  policy_arn = "arn:aws:iam::aws:policy/AWSXRayDaemonWriteAccess"
}

# --- Politicas especificas por funcion ---

data "aws_iam_policy_document" "eventbridge_put_events" {
  statement {
    actions   = ["events:PutEvents"]
    resources = [local.event_bus_arn]
  }
}

resource "aws_iam_policy" "eventbridge_put_events" {
  name   = "${local.name}-eventbridge-put-events"
  policy = data.aws_iam_policy_document.eventbridge_put_events.json
}

resource "aws_iam_role_policy_attachment" "put_events" {
  for_each = {
    registrar = aws_iam_role.lambda_registrar.name
    confirmar = aws_iam_role.lambda_confirmar.name
    expirar   = aws_iam_role.lambda_expirar.name
    pagos     = aws_iam_role.lambda_pagos.name
  }
  role       = each.value
  policy_arn = aws_iam_policy.eventbridge_put_events.arn
}

data "aws_iam_policy_document" "secrets_db_read" {
  statement {
    actions   = ["secretsmanager:GetSecretValue"]
    resources = [local.db_secret_arn]
  }
}

resource "aws_iam_policy" "secrets_db_read" {
  name   = "${local.name}-secrets-db-read"
  policy = data.aws_iam_policy_document.secrets_db_read.json
}

resource "aws_iam_role_policy_attachment" "secrets_db_read" {
  for_each   = local.vpc_lambda_roles
  role       = each.value
  policy_arn = aws_iam_policy.secrets_db_read.arn
}

data "aws_iam_policy_document" "sqs_reservas_consume" {
  statement {
    actions = [
      "sqs:ReceiveMessage",
      "sqs:DeleteMessage",
      "sqs:GetQueueAttributes",
      "sqs:ChangeMessageVisibility",
    ]
    resources = [local.sqs_reservas_arn]
  }
}

resource "aws_iam_role_policy" "registrar_sqs" {
  name   = "${local.name}-registrar-sqs"
  role   = aws_iam_role.lambda_registrar.id
  policy = data.aws_iam_policy_document.sqs_reservas_consume.json
}

data "aws_iam_policy_document" "notificaciones_policy" {
  statement {
    actions = [
      "sqs:ReceiveMessage",
      "sqs:DeleteMessage",
      "sqs:GetQueueAttributes",
      "sqs:ChangeMessageVisibility",
    ]
    resources = [local.sqs_notificaciones_arn]
  }

  statement {
    actions = [
      "ses:SendEmail",
      "ses:SendRawEmail",
    ]
    resources = [
      "arn:aws:ses:${var.aws_region}:${local.account_id}:identity/${var.ses_sender_email}",
      "arn:aws:ses:${var.aws_region}:${local.account_id}:identity/${var.ses_recipient_email}",
    ]
  }
}

resource "aws_iam_role_policy" "notificaciones" {
  name   = "${local.name}-notificaciones-policy"
  role   = aws_iam_role.lambda_notificaciones.id
  policy = data.aws_iam_policy_document.notificaciones_policy.json
}

# --- Roles de integracion de servicios AWS ---

resource "aws_iam_role" "apigw_sqs" {
  name               = "${local.name}-apigw-sqs-role"
  assume_role_policy = data.aws_iam_policy_document.apigw_assume.json
  tags               = local.common_tags
}

data "aws_iam_policy_document" "apigw_sqs_send" {
  statement {
    actions   = ["sqs:SendMessage"]
    resources = [local.sqs_reservas_arn]
  }
}

resource "aws_iam_role_policy" "apigw_sqs_send" {
  name   = "${local.name}-apigw-sqs-send"
  role   = aws_iam_role.apigw_sqs.id
  policy = data.aws_iam_policy_document.apigw_sqs_send.json
}

resource "aws_iam_role" "scheduler_expirar" {
  name               = "${local.name}-scheduler-expirar-role"
  assume_role_policy = data.aws_iam_policy_document.scheduler_assume.json
  tags               = local.common_tags
}

data "aws_iam_policy_document" "scheduler_invoke_expirar" {
  statement {
    actions   = ["lambda:InvokeFunction"]
    resources = [local.lambda_expirar_arn]
  }
}

resource "aws_iam_role_policy" "scheduler_invoke_expirar" {
  name   = "${local.name}-scheduler-invoke-expirar"
  role   = aws_iam_role.scheduler_expirar.id
  policy = data.aws_iam_policy_document.scheduler_invoke_expirar.json
}

resource "aws_iam_role" "vpc_flow_logs" {
  name               = "${local.name}-vpc-flow-logs-role"
  assume_role_policy = data.aws_iam_policy_document.flow_logs_assume.json
  tags               = local.common_tags
}

data "aws_iam_policy_document" "vpc_flow_logs_write" {
  statement {
    actions = [
      "logs:CreateLogStream",
      "logs:PutLogEvents",
      "logs:DescribeLogGroups",
      "logs:DescribeLogStreams",
    ]
    resources = [
      aws_cloudwatch_log_group.vpc_flow_logs.arn,
      "${aws_cloudwatch_log_group.vpc_flow_logs.arn}:*",
    ]
  }
}

resource "aws_iam_role_policy" "vpc_flow_logs_write" {
  name   = "${local.name}-vpc-flow-logs-write"
  role   = aws_iam_role.vpc_flow_logs.id
  policy = data.aws_iam_policy_document.vpc_flow_logs_write.json
}

resource "aws_iam_role" "backup" {
  name               = "${local.name}-backup-role"
  assume_role_policy = data.aws_iam_policy_document.backup_assume.json
  tags               = local.common_tags
}

resource "aws_iam_role_policy_attachment" "backup_service" {
  role       = aws_iam_role.backup.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForBackup"
}

resource "aws_iam_role_policy_attachment" "backup_restore" {
  role       = aws_iam_role.backup.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForRestores"
}
