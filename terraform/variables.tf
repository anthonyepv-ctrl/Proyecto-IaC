variable "project" {
  description = "Nombre del proyecto"
  type        = string
  default     = "tucochera"
}

variable "environment" {
  description = "Entorno de despliegue (dev, qa, prod)"
  type        = string
  default     = "dev"

  validation {
    condition     = contains(["dev", "qa", "prod"], var.environment)
    error_message = "El entorno debe ser dev, qa o prod."
  }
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
  description = "Tipo de instancia RDS (si es null usa el perfil del entorno)"
  type        = string
  default     = null
}

variable "db_allocated_storage" {
  description = "Almacenamiento en GB para RDS (si es null usa el perfil del entorno)"
  type        = number
  default     = null
}

variable "lambda_runtime" {
  description = "Runtime utilizado para las funciones Lambda"
  type        = string
  default     = "python3.12"
}

variable "lambda_memory_size" {
  description = "Memoria para Lambda en MB (si es null usa el perfil del entorno)"
  type        = number
  default     = null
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
  description = "Días de retención para logs en CloudWatch (si es null usa el perfil del entorno)"
  type        = number
  default     = null
}

variable "api_throttle_rate_limit" {
  description = "Rate limit en API Gateway (si es null usa el perfil del entorno)"
  type        = number
  default     = null
}

variable "api_throttle_burst_limit" {
  description = "Burst limit en API Gateway (si es null usa el perfil del entorno)"
  type        = number
  default     = null
}

variable "lambda_reserved_concurrency" {
  description = "Concurrencia reservada por funcion (-1 para no reservar en cuentas nuevas)"
  type        = number
  default     = -1
}

variable "db_multi_az" {
  description = "Habilitar Multi-AZ en RDS (si es null usa el perfil del entorno)"
  type        = bool
  default     = null
}

variable "enable_rds_proxy" {
  description = "Habilitar RDS Proxy y Secrets Manager (si es null usa el perfil del entorno)"
  type        = bool
  default     = null
}

variable "geo_restriction_locations" {
  description = "Paises permitidos en CloudFront (si es null usa el perfil del entorno)"
  type        = list(string)
  default     = null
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
