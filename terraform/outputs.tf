output "cloudfront_url" {
  description = "URL HTTPS principal de la aplicacion web en CloudFront"
  value       = "https://${aws_cloudfront_distribution.this.domain_name}"
}

output "api_url" {
  description = "URL base del stage de API Gateway REST"
  value       = aws_api_gateway_stage.this.invoke_url
}

output "waf_acl_arn" {
  description = "ARN del Web ACL de AWS WAFv2 asociado a CloudFront"
  value       = aws_wafv2_web_acl.frontend.arn
}

output "sqs_reservas_url" {
  description = "URL de la cola SQS FIFO de reservas"
  value       = aws_sqs_queue.reservas.url
}

output "eventbridge_bus_name" {
  description = "Nombre del bus personalizado de Amazon EventBridge"
  value       = aws_cloudwatch_event_bus.this.name
}

output "sns_alertas_ops_arn" {
  description = "ARN del topico SNS para alertas operativas de CloudWatch"
  value       = aws_sns_topic.alertas_ops.arn
}

output "backup_vault_name" {
  description = "Nombre de la boveda de AWS Backup para respaldos de RDS"
  value       = aws_backup_vault.this.name
}