locals {
  name = "${var.project}-${var.environment}"

  common_tags = {
    Project     = var.project
    Environment = var.environment
    ManagedBy   = "terraform"
  }

  # Configuracion diferenciada por entorno (se refleja en Infracost y capacidad)
  env_config = {
    dev = {
      db_instance_class         = "db.t4g.micro"
      db_allocated_storage      = 20
      db_multi_az               = false
      enable_rds_proxy          = false
      db_backup_retention       = 7
      backup_delete_after       = 7
      log_retention_days        = 7
      lambda_memory_size        = 256
      waf_rate_limit            = 1000
      api_throttle_rate_limit   = 50
      api_throttle_burst_limit  = 100
      cf_price_class            = "PriceClass_100"
      geo_restriction_locations = ["PE", "US"]
    }
    qa = {
      db_instance_class         = "db.t4g.small"
      db_allocated_storage      = 30
      db_multi_az               = true
      enable_rds_proxy          = false
      db_backup_retention       = 14
      backup_delete_after       = 14
      log_retention_days        = 30
      lambda_memory_size        = 256
      waf_rate_limit            = 500
      api_throttle_rate_limit   = 100
      api_throttle_burst_limit  = 200
      cf_price_class            = "PriceClass_100"
      geo_restriction_locations = ["PE", "US"]
    }
    prod = {
      db_instance_class         = "db.t4g.medium"
      db_allocated_storage      = 50
      db_multi_az               = true
      enable_rds_proxy          = true
      db_backup_retention       = 35
      backup_delete_after       = 35
      log_retention_days        = 365
      lambda_memory_size        = 512
      waf_rate_limit            = 300
      api_throttle_rate_limit   = 100
      api_throttle_burst_limit  = 200
      cf_price_class            = "PriceClass_All"
      geo_restriction_locations = ["PE"]
    }
  }

  cfg = local.env_config[var.environment]

  db_instance_class         = coalesce(var.db_instance_class, local.cfg.db_instance_class)
  db_allocated_storage      = coalesce(var.db_allocated_storage, local.cfg.db_allocated_storage)
  db_multi_az               = coalesce(var.db_multi_az, local.cfg.db_multi_az)
  enable_rds_proxy          = coalesce(var.enable_rds_proxy, local.cfg.enable_rds_proxy)
  db_backup_retention       = local.cfg.db_backup_retention
  backup_delete_after       = local.cfg.backup_delete_after
  log_retention_days        = coalesce(var.log_retention_days, local.cfg.log_retention_days)
  lambda_memory_size        = coalesce(var.lambda_memory_size, local.cfg.lambda_memory_size)
  waf_rate_limit            = local.cfg.waf_rate_limit
  api_throttle_rate_limit   = coalesce(var.api_throttle_rate_limit, local.cfg.api_throttle_rate_limit)
  api_throttle_burst_limit  = coalesce(var.api_throttle_burst_limit, local.cfg.api_throttle_burst_limit)
  cf_price_class            = local.cfg.cf_price_class
  geo_restriction_locations = coalesce(var.geo_restriction_locations, local.cfg.geo_restriction_locations)

  # Zonas de disponibilidad
  az_a = var.availability_zones[0]
  az_b = var.availability_zones[1]

  # Nombres estandarizados de subredes
  subnet_name_app_a = "${local.name}-subnet-app-a"
  subnet_name_app_b = "${local.name}-subnet-app-b"
  subnet_name_db_a  = "${local.name}-subnet-db-a"
  subnet_name_db_b  = "${local.name}-subnet-db-b"

  # Bus de eventos para coreografia
  event_bus_name = "${local.name}-bus"
}
