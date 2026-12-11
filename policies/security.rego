package main

# RNF-13: La base de datos RDS nunca debe ser publicamente accesible
deny[msg] {
  some name
  rds := input.resource.aws_db_instance[name]
  rds.publicly_accessible == true
  msg := sprintf("RDS '%s' no puede tener publicly_accessible = true (RNF-13)", [name])
}

# RNF-12: El almacenamiento de RDS debe estar cifrado
deny[msg] {
  some name
  rds := input.resource.aws_db_instance[name]
  not rds.storage_encrypted
  msg := sprintf("RDS '%s' debe tener storage_encrypted = true (RNF-12)", [name])
}

# RNF-13: Los buckets S3 deben bloquear ACLs publicas
deny[msg] {
  some name
  pab := input.resource.aws_s3_bucket_public_access_block[name]
  not pab.block_public_acls
  msg := sprintf("S3 Public Access Block '%s' debe tener block_public_acls = true (RNF-13)", [name])
}

# RNF-13: Ninguna regla de ingreso de Security Group debe abrir 0.0.0.0/0
deny[msg] {
  some name
  rule := input.resource.aws_vpc_security_group_ingress_rule[name]
  rule.cidr_ipv4 == "0.0.0.0/0"
  msg := sprintf("Security Group ingress '%s' no puede abrir 0.0.0.0/0 (RNF-13)", [name])
}

# RNF-29: Todos los recursos deben heredar tags obligatorios de gobierno y mantenibilidad
deny[msg] {
  tags := input.locals[_].common_tags
  required := {"Project", "Environment", "ManagedBy"}
  some tag
  required[tag]
  not tags[tag]
  msg := sprintf("local.common_tags debe incluir el tag obligatorio '%s' (RNF-29)", [tag])
}
