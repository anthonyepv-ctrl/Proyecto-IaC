resource "aws_api_gateway_rest_api" "this" {
  name        = "${local.name}-api"
  description = "API REST de TuCochera"

  endpoint_configuration {
    types = ["REGIONAL"]
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_api_gateway_authorizer" "cognito" {
  name          = "${local.name}-cognito-authorizer"
  rest_api_id   = aws_api_gateway_rest_api.this.id
  type          = "COGNITO_USER_POOLS"
  provider_arns = [aws_cognito_user_pool.this.arn]
}

resource "aws_api_gateway_request_validator" "this" {
  rest_api_id                 = aws_api_gateway_rest_api.this.id
  name                        = "${local.name}-validator"
  validate_request_body       = true
  validate_request_parameters = true
}

# --- Recursos de ruta ---

resource "aws_api_gateway_resource" "api" {
  rest_api_id = aws_api_gateway_rest_api.this.id
  parent_id   = aws_api_gateway_rest_api.this.root_resource_id
  path_part   = "api"
}

resource "aws_api_gateway_resource" "sedes" {
  rest_api_id = aws_api_gateway_rest_api.this.id
  parent_id   = aws_api_gateway_resource.api.id
  path_part   = "sedes"
}

resource "aws_api_gateway_resource" "disponibilidad" {
  rest_api_id = aws_api_gateway_rest_api.this.id
  parent_id   = aws_api_gateway_resource.api.id
  path_part   = "disponibilidad"
}

resource "aws_api_gateway_resource" "reservas" {
  rest_api_id = aws_api_gateway_rest_api.this.id
  parent_id   = aws_api_gateway_resource.api.id
  path_part   = "reservas"
}

resource "aws_api_gateway_resource" "reserva_id" {
  rest_api_id = aws_api_gateway_rest_api.this.id
  parent_id   = aws_api_gateway_resource.reservas.id
  path_part   = "{id}"
}

resource "aws_api_gateway_resource" "pagos" {
  rest_api_id = aws_api_gateway_rest_api.this.id
  parent_id   = aws_api_gateway_resource.api.id
  path_part   = "pagos"
}

resource "aws_api_gateway_resource" "pagos_webhook" {
  rest_api_id = aws_api_gateway_rest_api.this.id
  parent_id   = aws_api_gateway_resource.pagos.id
  path_part   = "webhook"
}

# --- Rutas de lectura (disponibilidad) ---

resource "aws_api_gateway_method" "sedes_get" {
  #checkov:skip=CKV_AWS_59:Consulta publica de sedes sin autenticacion requerida
  rest_api_id          = aws_api_gateway_rest_api.this.id
  resource_id          = aws_api_gateway_resource.sedes.id
  http_method          = "GET"
  authorization        = "NONE"
  request_validator_id = aws_api_gateway_request_validator.this.id
}

resource "aws_api_gateway_integration" "sedes_get" {
  rest_api_id             = aws_api_gateway_rest_api.this.id
  resource_id             = aws_api_gateway_resource.sedes.id
  http_method             = aws_api_gateway_method.sedes_get.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = aws_lambda_function.disponibilidad.invoke_arn
}

resource "aws_api_gateway_method" "disponibilidad_get" {
  #checkov:skip=CKV_AWS_59:Consulta publica de disponibilidad de espacios sin autenticacion
  rest_api_id          = aws_api_gateway_rest_api.this.id
  resource_id          = aws_api_gateway_resource.disponibilidad.id
  http_method          = "GET"
  authorization        = "NONE"
  request_validator_id = aws_api_gateway_request_validator.this.id
}

resource "aws_api_gateway_integration" "disponibilidad_get" {
  rest_api_id             = aws_api_gateway_rest_api.this.id
  resource_id             = aws_api_gateway_resource.disponibilidad.id
  http_method             = aws_api_gateway_method.disponibilidad_get.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = aws_lambda_function.disponibilidad.invoke_arn
}

resource "aws_api_gateway_method" "reservas_id_get" {
  rest_api_id          = aws_api_gateway_rest_api.this.id
  resource_id          = aws_api_gateway_resource.reserva_id.id
  http_method          = "GET"
  authorization        = "COGNITO_USER_POOLS"
  authorizer_id        = aws_api_gateway_authorizer.cognito.id
  request_validator_id = aws_api_gateway_request_validator.this.id

  request_parameters = {
    "method.request.path.id" = true
  }
}

resource "aws_api_gateway_integration" "reservas_id_get" {
  rest_api_id             = aws_api_gateway_rest_api.this.id
  resource_id             = aws_api_gateway_resource.reserva_id.id
  http_method             = aws_api_gateway_method.reservas_id_get.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = aws_lambda_function.disponibilidad.invoke_arn
}

resource "aws_lambda_permission" "api_disponibilidad" {
  statement_id  = "AllowAPIGatewayInvokeDisponibilidad"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.disponibilidad.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_api_gateway_rest_api.this.execution_arn}/*/*"
}

# --- Ruta asincrona de reservas: integracion directa a SQS FIFO ---

resource "aws_api_gateway_method" "reservas_post" {
  rest_api_id          = aws_api_gateway_rest_api.this.id
  resource_id          = aws_api_gateway_resource.reservas.id
  http_method          = "POST"
  authorization        = "COGNITO_USER_POOLS"
  authorizer_id        = aws_api_gateway_authorizer.cognito.id
  request_validator_id = aws_api_gateway_request_validator.this.id
}

resource "aws_api_gateway_integration" "reservas_post" {
  rest_api_id             = aws_api_gateway_rest_api.this.id
  resource_id             = aws_api_gateway_resource.reservas.id
  http_method             = aws_api_gateway_method.reservas_post.http_method
  type                    = "AWS"
  integration_http_method = "POST"
  uri                     = "arn:aws:apigateway:${var.aws_region}:sqs:path/${local.account_id}/${aws_sqs_queue.reservas.name}"
  credentials             = aws_iam_role.apigw_sqs.arn
  passthrough_behavior    = "NEVER"

  request_parameters = {
    "integration.request.header.Content-Type" = "'application/x-www-form-urlencoded'"
  }

  request_templates = {
    "application/json" = <<-EOF
      #set($q = '"')
      #set($body = "{$${q}reserva_id$${q}:$${q}$context.requestId$${q},$${q}sede_id$${q}:$input.json('$.sede_id'),$${q}espacio_numero$${q}:$input.json('$.espacio_numero'),$${q}email_cliente$${q}:$input.json('$.email_cliente'),$${q}inicio$${q}:$input.json('$.inicio'),$${q}fin$${q}:$input.json('$.fin')}")
      Action=SendMessage&MessageGroupId=sede-$input.path('$.sede_id')-espacio-$input.path('$.espacio_numero')&MessageDeduplicationId=$util.urlEncode($context.requestId)&MessageBody=$util.urlEncode($body)
    EOF
  }
}

resource "aws_api_gateway_method_response" "reservas_post_202" {
  rest_api_id = aws_api_gateway_rest_api.this.id
  resource_id = aws_api_gateway_resource.reservas.id
  http_method = aws_api_gateway_method.reservas_post.http_method
  status_code = "202"

  response_models = {
    "application/json" = "Empty"
  }
}

resource "aws_api_gateway_integration_response" "reservas_post_202" {
  rest_api_id = aws_api_gateway_rest_api.this.id
  resource_id = aws_api_gateway_resource.reservas.id
  http_method = aws_api_gateway_method.reservas_post.http_method
  status_code = aws_api_gateway_method_response.reservas_post_202.status_code

  response_templates = {
    "application/json" = <<-EOF
      {"reserva_id":"$context.requestId","estado":"en_cola"}
    EOF
  }

  depends_on = [aws_api_gateway_integration.reservas_post]
}

# --- Ruta webhook de pagos ---

resource "aws_api_gateway_method" "pagos_webhook_post" {
  #checkov:skip=CKV_AWS_59:Webhook externo autenticado mediante cabecera HMAC X-Webhook-Secret en Lambda pagos
  rest_api_id          = aws_api_gateway_rest_api.this.id
  resource_id          = aws_api_gateway_resource.pagos_webhook.id
  http_method          = "POST"
  authorization        = "NONE"
  request_validator_id = aws_api_gateway_request_validator.this.id
}

resource "aws_api_gateway_integration" "pagos_webhook_post" {
  rest_api_id             = aws_api_gateway_rest_api.this.id
  resource_id             = aws_api_gateway_resource.pagos_webhook.id
  http_method             = aws_api_gateway_method.pagos_webhook_post.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = aws_lambda_function.pagos.invoke_arn
}

resource "aws_lambda_permission" "api_pagos" {
  statement_id  = "AllowAPIGatewayInvokePagos"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.pagos.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_api_gateway_rest_api.this.execution_arn}/*/POST/api/pagos/webhook"
}

# --- Despliegue, logs de acceso y throttling ---

resource "aws_cloudwatch_log_group" "api_access" {
  #checkov:skip=CKV_AWS_338:Retencion de 30 dias en dev por costo
  #checkov:skip=CKV_AWS_158:Sin KMS CMK en dev; cifrado administrado por CloudWatch Logs
  name              = "/aws/apigateway/${local.name}-access"
  retention_in_days = local.log_retention_days
  tags              = local.common_tags
}

resource "aws_api_gateway_deployment" "this" {
  rest_api_id = aws_api_gateway_rest_api.this.id

  triggers = {
    redeployment = sha1(jsonencode([
      aws_api_gateway_authorizer.cognito.id,
      aws_api_gateway_request_validator.this.id,
      aws_api_gateway_resource.api.id,
      aws_api_gateway_resource.sedes.id,
      aws_api_gateway_resource.disponibilidad.id,
      aws_api_gateway_resource.reservas.id,
      aws_api_gateway_resource.reserva_id.id,
      aws_api_gateway_resource.pagos.id,
      aws_api_gateway_resource.pagos_webhook.id,
      aws_api_gateway_method.sedes_get.id,
      aws_api_gateway_method.disponibilidad_get.id,
      aws_api_gateway_method.reservas_id_get.id,
      aws_api_gateway_method.reservas_post.id,
      aws_api_gateway_method.pagos_webhook_post.id,
      aws_api_gateway_integration.sedes_get.id,
      aws_api_gateway_integration.disponibilidad_get.id,
      aws_api_gateway_integration.reservas_id_get.id,
      aws_api_gateway_integration.reservas_post.id,
      aws_api_gateway_integration.reservas_post.request_templates,
      aws_api_gateway_integration.pagos_webhook_post.id,
      aws_api_gateway_method_response.reservas_post_202.id,
      aws_api_gateway_integration_response.reservas_post_202.id,
    ]))
  }

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_api_gateway_stage" "this" {
  #checkov:skip=CKV_AWS_120:Sin cache en API Gateway para evitar lecturas obsoletas de disponibilidad
  #checkov:skip=CKV2_AWS_29:WAFv2 aplicado en el borde sobre CloudFront delante de /api/*
  #checkov:skip=CKV2_AWS_51:Autenticacion mutua TLS delegada a Cognito JWT y X-Webhook-Secret en dev
  #checkov:skip=CKV2_AWS_4:Execution logging omitido en dev para no alterar el singleton global aws_api_gateway_account; access logs activos
  deployment_id        = aws_api_gateway_deployment.this.id
  rest_api_id          = aws_api_gateway_rest_api.this.id
  stage_name           = var.environment
  xray_tracing_enabled = true

  access_log_settings {
    destination_arn = aws_cloudwatch_log_group.api_access.arn
    format = jsonencode({
      requestId    = "$context.requestId"
      ip           = "$context.identity.sourceIp"
      httpMethod   = "$context.httpMethod"
      resourcePath = "$context.resourcePath"
      status       = "$context.status"
      latency      = "$context.responseLatency"
    })
  }
}

resource "aws_api_gateway_method_settings" "this" {
  #checkov:skip=CKV_AWS_225:Cache deshabilitado intencionalmente para disponibilidad en tiempo real
  #checkov:skip=CKV_AWS_308:Sin cache en API Gateway; no aplica cifrado de cache
  rest_api_id = aws_api_gateway_rest_api.this.id
  stage_name  = aws_api_gateway_stage.this.stage_name
  method_path = "*/*"

  settings {
    metrics_enabled        = true
    data_trace_enabled     = false
    throttling_rate_limit  = local.api_throttle_rate_limit
    throttling_burst_limit = local.api_throttle_burst_limit
  }

  depends_on = [
    aws_api_gateway_method.sedes_get,
    aws_api_gateway_method.disponibilidad_get,
    aws_api_gateway_method.reservas_id_get,
    aws_api_gateway_method.reservas_post,
    aws_api_gateway_method.pagos_webhook_post,
  ]
}

output "api_invoke_url" {
  description = "URL base del stage de API Gateway"
  value       = aws_api_gateway_stage.this.invoke_url
}
