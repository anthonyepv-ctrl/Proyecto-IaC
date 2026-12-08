resource "aws_cognito_user_pool" "this" {
  #checkov:skip=CKV_AWS_398:Advanced Security (ENFORCED) requiere plan Plus de pago; en dev se usa politica de contrasena estricta
  name                     = "${local.name}-users"
  username_attributes      = ["email"]
  auto_verified_attributes = ["email"]
  deletion_protection      = var.environment == "prod" ? "ACTIVE" : "INACTIVE"

  password_policy {
    minimum_length                   = 8
    require_lowercase                = true
    require_uppercase                = true
    require_numbers                  = true
    require_symbols                  = true
    temporary_password_validity_days = 7
  }

  account_recovery_setting {
    recovery_mechanism {
      name     = "verified_email"
      priority = 1
    }
  }

  tags = {
    Name = "${local.name}-cognito-pool"
  }
}

resource "aws_cognito_user_pool_client" "this" {
  name         = "${local.name}-web-client"
  user_pool_id = aws_cognito_user_pool.this.id

  generate_secret = false

  explicit_auth_flows = [
    "ALLOW_USER_PASSWORD_AUTH",
    "ALLOW_USER_SRP_AUTH",
    "ALLOW_REFRESH_TOKEN_AUTH",
  ]

  token_validity_units {
    access_token  = "minutes"
    id_token      = "minutes"
    refresh_token = "days"
  }

  access_token_validity  = 60
  id_token_validity      = 60
  refresh_token_validity = 30

  prevent_user_existence_errors = "ENABLED"
  enable_token_revocation       = true
}

output "cognito_user_pool_id" {
  description = "ID del User Pool de Amazon Cognito"
  value       = aws_cognito_user_pool.this.id
}

output "cognito_client_id" {
  description = "ID del cliente web de Amazon Cognito"
  value       = aws_cognito_user_pool_client.this.id
}
