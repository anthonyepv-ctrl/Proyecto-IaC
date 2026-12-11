resource "aws_sqs_queue" "reservas_dlq" {
  #checkov:skip=CKV_AWS_27:SSE-SQS administrado por AWS sin KMS CMK en dev
  name                        = "${local.name}-reservas-dlq.fifo"
  fifo_queue                  = true
  content_based_deduplication = true
  message_retention_seconds   = 1209600
  sqs_managed_sse_enabled     = true
  tags                        = local.common_tags
}

resource "aws_sqs_queue" "reservas" {
  #checkov:skip=CKV_AWS_27:SSE-SQS administrado por AWS sin KMS CMK en dev
  name                        = "${local.name}-reservas.fifo"
  fifo_queue                  = true
  content_based_deduplication = true
  visibility_timeout_seconds  = 90
  sqs_managed_sse_enabled     = true

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.reservas_dlq.arn
    maxReceiveCount     = 3
  })

  tags = local.common_tags
}

resource "aws_lambda_event_source_mapping" "reservas" {
  event_source_arn        = aws_sqs_queue.reservas.arn
  function_name           = aws_lambda_function.registrar.arn
  batch_size              = 1
  function_response_types = ["ReportBatchItemFailures"]
}

resource "aws_cloudwatch_event_bus" "this" {
  name = local.event_bus_name
  tags = local.common_tags
}

resource "aws_cloudwatch_event_rule" "pago_confirmado" {
  name           = "${local.name}-pago-confirmado"
  description    = "Enruta eventos PagoConfirmado hacia la Lambda confirmar"
  event_bus_name = aws_cloudwatch_event_bus.this.name

  event_pattern = jsonencode({
    source        = ["tucochera.pagos"]
    "detail-type" = ["PagoConfirmado"]
  })

  tags = local.common_tags
}

resource "aws_cloudwatch_event_target" "pago_confirmado" {
  rule           = aws_cloudwatch_event_rule.pago_confirmado.name
  event_bus_name = aws_cloudwatch_event_bus.this.name
  target_id      = "confirmar-reserva"
  arn            = aws_lambda_function.confirmar.arn
}

resource "aws_lambda_permission" "eventbridge_confirmar" {
  statement_id  = "AllowEventBridgeInvokeConfirmar"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.confirmar.function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.pago_confirmado.arn
}

resource "aws_sqs_queue" "notificaciones_dlq" {
  #checkov:skip=CKV_AWS_27:SSE-SQS administrado por AWS sin KMS CMK en dev
  name                      = "${local.name}-notificaciones-dlq"
  message_retention_seconds = 1209600
  sqs_managed_sse_enabled   = true
  tags                      = local.common_tags
}

resource "aws_sqs_queue" "notificaciones" {
  #checkov:skip=CKV_AWS_27:SSE-SQS administrado por AWS sin KMS CMK en dev
  name                       = "${local.name}-notificaciones"
  visibility_timeout_seconds = 90
  sqs_managed_sse_enabled    = true

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.notificaciones_dlq.arn
    maxReceiveCount     = 3
  })

  tags = local.common_tags
}

resource "aws_cloudwatch_event_rule" "notificaciones" {
  name           = "${local.name}-notificaciones"
  description    = "Enruta eventos de estado de reserva hacia la cola SQS de notificaciones"
  event_bus_name = aws_cloudwatch_event_bus.this.name

  event_pattern = jsonencode({
    source        = ["tucochera.reservas"]
    "detail-type" = ["ReservaPendiente", "ReservaConfirmada", "ReservaExpirada"]
  })

  tags = local.common_tags
}

resource "aws_cloudwatch_event_target" "notificaciones" {
  rule           = aws_cloudwatch_event_rule.notificaciones.name
  event_bus_name = aws_cloudwatch_event_bus.this.name
  target_id      = "sqs-notificaciones"
  arn            = aws_sqs_queue.notificaciones.arn
}

data "aws_iam_policy_document" "sqs_notificaciones" {
  statement {
    sid       = "AllowEventBridgeSendMessage"
    actions   = ["sqs:SendMessage"]
    resources = [aws_sqs_queue.notificaciones.arn]

    principals {
      type        = "Service"
      identifiers = ["events.amazonaws.com"]
    }

    condition {
      test     = "ArnEquals"
      variable = "aws:SourceArn"
      values   = [aws_cloudwatch_event_rule.notificaciones.arn]
    }
  }
}

resource "aws_sqs_queue_policy" "notificaciones" {
  queue_url = aws_sqs_queue.notificaciones.id
  policy    = data.aws_iam_policy_document.sqs_notificaciones.json
}

resource "aws_lambda_event_source_mapping" "notificaciones" {
  event_source_arn        = aws_sqs_queue.notificaciones.arn
  function_name           = aws_lambda_function.notificaciones.arn
  batch_size              = 5
  function_response_types = ["ReportBatchItemFailures"]
}

resource "aws_scheduler_schedule" "expirar" {
  #checkov:skip=CKV_AWS_297:Sin KMS CMK en dev; cifrado administrado por EventBridge Scheduler
  name                = "${local.name}-expirar-reservas"
  schedule_expression = "rate(1 minute)"

  flexible_time_window {
    mode = "OFF"
  }

  target {
    arn      = aws_lambda_function.expirar.arn
    role_arn = aws_iam_role.scheduler_expirar.arn
  }
}

resource "aws_ses_email_identity" "sender" {
  email = var.ses_sender_email
}

resource "aws_ses_email_identity" "recipient" {
  count = var.ses_recipient_email != var.ses_sender_email ? 1 : 0
  email = var.ses_recipient_email
}
