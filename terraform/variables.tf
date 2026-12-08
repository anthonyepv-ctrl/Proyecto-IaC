variable "project" {
  description = "Nombre del proyecto"
  type        = string
  default     = "tucochera"
}

variable "environment" {
  description = "Entorno de despliegue (dev, qa, prod)"
  type        = string
  default     = "dev"
}

variable "aws_region" {
  description = "Región de AWS donde se despliega la infraestructura"
  type        = string
  default     = "us-east-2"
}

variable "aws_profile" {
  description = "Perfil de AWS CLI configurado para autenticación"
  type        = string
  default     = "default"
}


variable "vpc_cidr" {
  description = "Bloque CIDR principal de la VPC"
  type        = string
  default     = "10.0.0.0/16"
}

variable "availability_zones" {
  description = "Zonas de disponibilidad para distribuir las subredes"
  type        = list(string)
  default     = ["us-east-2a", "us-east-2b"]
}

variable "subnet_cidr_app_a" {
  description = "Bloque CIDR para la subred privada de aplicación en AZ a"
  type        = string
  default     = "10.0.1.0/24"
}

variable "subnet_cidr_app_b" {
  description = "Bloque CIDR para la subred privada de aplicación en AZ b"
  type        = string
  default     = "10.0.2.0/24"
}

variable "subnet_cidr_db_a" {
  description = "Bloque CIDR para la subred privada de base de datos en AZ a"
  type        = string
  default     = "10.0.3.0/24"
}

variable "subnet_cidr_db_b" {
  description = "Bloque CIDR para la subred privada de base de datos en AZ b"
  type        = string
  default     = "10.0.4.0/24"
}

variable "db_name" {
  description = "Nombre de la base de datos inicial en PostgreSQL"
  type        = string
  default     = "tucochera"
}

variable "db_username" {
  description = "Nombre del usuario administrador de la base de datos"
  type        = string
  default     = "tucochera_admin"
}

variable "db_instance_class" {
  description = "Tipo de instancia para la base de datos RDS"
  type        = string
  default     = "db.t4g.micro"
}

variable "db_allocated_storage" {
  description = "Almacenamiento asignado en GB para la base de datos RDS"
  type        = number
  default     = 20
}

variable "lambda_runtime" {
  description = "Runtime utilizado para las funciones Lambda"
  type        = string
  default     = "python3.12"
}

variable "lambda_memory_size" {
  description = "Memoria asignada a las funciones Lambda en MB"
  type        = number
  default     = 256
}

variable "lambda_timeout" {
  description = "Tiempo máximo de ejecución para las funciones Lambda en segundos"
  type        = number
  default     = 15
}

variable "lambda_timeout_consulta" {
  description = "Tiempo máximo de ejecución de la Lambda de consultas en segundos"
  type        = number
  default     = 5
}

variable "log_retention_days" {
  description = "Días de retención para los grupos de logs en CloudWatch"
  type        = number
  default     = 30
}

variable "api_throttle_rate_limit" {
  description = "Límite de solicitudes por segundo (rate limit) en API Gateway"
  type        = number
  default     = 100
}

variable "api_throttle_burst_limit" {
  description = "Límite de ráfaga (burst limit) en API Gateway"
  type        = number
  default     = 200
}

variable "lambda_reserved_concurrency" {
  description = "Concurrencia reservada por funcion (-1 para no reservar en cuentas nuevas)"
  type        = number
  default     = -1
}

variable "db_multi_az" {
  description = "Habilitar despliegue Multi-AZ en RDS PostgreSQL"
  type        = bool
  default     = false
}

variable "enable_rds_proxy" {
  description = "Habilitar Amazon RDS Proxy y Secrets Manager para agrupar conexiones"
  type        = bool
  default     = false
}

variable "geo_restriction_locations" {
  description = "Paises permitidos en CloudFront geo_restriction"
  type        = list(string)
  default     = ["PE", "US"]
}

variable "ses_sender_email" {
  description = "Correo remitente verificado en Amazon SES"
  type        = string
  default     = "notificaciones@tucochera.pe"
}

variable "ses_recipient_email" {
  description = "Correo destinatario de pruebas verificado en Amazon SES Sandbox"
  type        = string
  default     = "pruebas@tucochera.pe"
}

variable "alert_email" {
  description = "Correo del equipo de operaciones para alarmas SNS"
  type        = string
  default     = "ops@tucochera.pe"
}

variable "webhook_secret" {
  description = "Secreto compartido para validar peticiones de la pasarela de pagos"
  type        = string
  sensitive   = true
  default     = "dev-webhook-secret-change-me"
}
