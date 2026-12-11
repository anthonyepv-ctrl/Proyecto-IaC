# TuCochera — Infraestructura como Código (IaC) en AWS con Terraform

Este repositorio contiene la infraestructura como código (IaC), el backend serverless y los pipelines DevOps para desplegar **TuCochera**, una plataforma web transaccional de gestión y reserva de espacios de estacionamiento en tiempo real para **12 sedes** a nivel nacional en Perú (60 espacios por sede, **720 espacios totales**).

---

## 1. Arquitectura del Sistema

El sistema implementa una arquitectura serverless basada en **coreografía orientada a eventos** en la región **`us-east-2` (Ohio)**, con **AWS WAFv2 en `us-east-1`** (requisito de CloudFront).

```text
INTERNET
   │
   ├── CloudFront (HTTPS) + WAFv2 (us-east-1: OWASP, SQLi, Rate Limit 300 req/5m en /api/reservas)
   │      ├── S3 privado (OAC)     ──► Frontend estático (HTML / CSS / JS)
   │      └── /api/*               ──► API Gateway REST (+ Cognito JWT)
   │                                      ├── GET /sedes, /disponibilidad, /reservas/{id} ──► Lambda disponibilidad (VPC)
   │                                      ├── POST /reservas (VTL directo, 202 Accepted)  ──► SQS FIFO (+ DLQ 14d) ──► Lambda registrar (VPC)
   │                                      └── POST /pagos/webhook (X-Webhook-Secret)      ──► Lambda pagos (fuera de VPC)
   │
   ├── EventBridge Custom Bus (Coreografía)
   │      ├── PagoConfirmado                                    ──► Lambda confirmar (VPC, actualización idempotente)
   │      └── ReservaPendiente / ReservaConfirmada / Expirada   ──► SQS Notificaciones (+ DLQ 14d) ──► Lambda notificaciones ──► Amazon SES
   │
   ├── EventBridge Scheduler (cada 1 min) ──► Lambda expirar (VPC, libera reservas > 15 min sin pago)
   │
   └── Observabilidad y Respaldo
          ├── CloudWatch Logs (7d/30d/365d), Dashboard y 5 Alarmas (< 5 min) ──► SNS Alertas Ops
          └── AWS Backup (Vault + Plan diario 03:00 PET, retención 7d/14d/35d) ──► RDS PostgreSQL 16

VPC 10.0.0.0/16 (Completamente Privada — us-east-2)
├── app-a  10.0.1.0/24  (us-east-2a)  ──► Lambdas en VPC + VPC Interface Endpoint (EventBridge)
├── app-b  10.0.2.0/24  (us-east-2b)  ──► Alta disponibilidad de Lambdas + VPCE
├── db-a   10.0.3.0/24  (us-east-2a)  ──► RDS PostgreSQL 16 (Primaria) + RDS Proxy (opcional)
└── db-b   10.0.4.0/24  (us-east-2b)  ──► RDS Subnet Group / Standby (Multi-AZ parametrizado)
```

### Principios de Seguridad, Red y Concurrencia
- **Cero exposición a internet para la VPC:** No se despliega Internet Gateway (IGW) ni NAT Gateway. Las 5 Lambdas transaccionales dentro de la VPC publican eventos de forma privada mediante un **VPC Interface Endpoint** hacia EventBridge (TCP `443`) y cuentan con **VPC Flow Logs** activos.
- **Microsegmentación por Security Groups:**
  - El Security Group por defecto de la VPC está completamente cerrado.
  - `lambda` solo permite tráfico saliente por TCP `5432` hacia `rds` y TCP `443` hacia `vpc_endpoints`.
  - `rds` solo acepta tráfico entrante por TCP `5432` desde `lambda`.
- **Roles de mínimo privilegio y cifrado:** 7 roles IAM dedicados para Lambdas y 4 roles de servicio (`apigw_sqs`, `scheduler_expirar`, `vpc_flow_logs`, `backup`). Cifrado en tránsito (TLS 1.2+) y en reposo administrado por AWS (`AES-256`, `SSE-S3`, `SSE-SQS`).
- **Control estricto anti-choques:** SQS FIFO con deduplicación + bloqueo en transacción y restricción SQL `EXCLUDE USING gist` (`btree_gist`) sobre `(sede_id, espacio_numero, tstzrange(inicio, fin))` para reservas activas (`pendiente_pago`, `confirmada`).
- **Configuración diferenciada por entorno (`dev`, `qa`, `prod`) y modo estrés:** `locals.tf` centraliza un mapa `env_config` combinado con `terraform/envs/{dev,qa,prod}.tfvars` para ajustar instancia RDS, Multi-AZ, RDS Proxy, memoria Lambda, retención de backups/logs, WAF y CloudFront según el entorno (además de permitir overrides puntuales de `db_multi_az` y `enable_rds_proxy` en pruebas de carga).

---

## 2. Estructura del Proyecto

```text
Proyecto-IaC/
├── .github/
│   └── workflows/
│       ├── pr-plan.yml              # CI bloqueante: build, fmt, validate, py_compile, Checkov, OPA, Infracost
│       └── deploy-dev.yml           # CD "Deploy Infrastructura AWS" (OIDC, multi-entorno dev/qa/prod)
├── policies/
│   └── security.rego                # Políticas OPA / Conftest (RDS, S3, SGs y tags obligatorios)
├── terraform/
│   ├── envs/                        # Valores por entorno (dev.tfvars, qa.tfvars, prod.tfvars)
│   ├── backend.tf                   # Backend remoto en S3 con use_lockfile = true
│   ├── providers.tf                 # AWS us-east-2 + alias us_east_1 (WAFv2), random, archive
│   ├── variables.tf                 # Variables globales, selector environment y overrides opcionales
│   ├── locals.tf                    # Prefijos, tags, bus de eventos y mapa env_config (dev/qa/prod)
│   ├── network.tf                   # VPC, 4 subredes privadas, Flow Logs, default SG cerrado, VPCE EventBridge
│   ├── security.tf                  # Security Groups (lambda, rds, vpc_endpoints) y reglas explícitas
│   ├── cognito.tf                   # Amazon Cognito User Pool + App Client (JWT 60 min)
│   ├── iam.tf                       # Roles IAM de mínimo privilegio (7 Lambdas + 4 servicios)
│   ├── database.tf                  # RDS PostgreSQL 16 + Secrets Manager y RDS Proxy opcionales
│   ├── frontend.tf                  # S3 privado + OAC + CloudFront + WAFv2 (us-east-1)
│   ├── lambda.tf                    # 7 funciones Lambda (Python 3.12) + CloudWatch Log Groups por entorno
│   ├── messaging.tf                 # SQS FIFO + DLQ, EventBridge Bus/Reglas, Scheduler 1m, SQS Notif + DLQ, SES
│   ├── api.tf                       # API Gateway REST + Cognito Authorizer + integración VTL->SQS FIFO
│   ├── observability.tf             # SNS Alertas Ops, 5 alarmas CloudWatch, Dashboard y AWS Backup
│   ├── outputs.tf                   # Salidas consolidadas para scripts y evidencias
│   ├── backend.hcl.example          # Plantilla de configuración del backend remoto S3
│   └── terraform.tfvars.example     # Plantilla de variables para despliegue
├── app/
│   ├── backend/
│   │   ├── common/                  # Conexión TLS a PostgreSQL (db.py), helpers HTTP y certificados
│   │   ├── db_init/                 # Inicialización de esquema SQL (btree_gist) y seed de 12 sedes
│   │   ├── disponibilidad/          # GET /api/sedes, /api/disponibilidad y /api/reservas/{id}
│   │   ├── registrar/               # Consumidor SQS FIFO -> INSERT transaccional -> EventBridge
│   │   ├── pagos/                   # Webhook de pagos -> EventBridge (PagoConfirmado)
│   │   ├── confirmar/               # Consumidor PagoConfirmado -> UPDATE idempotente -> EventBridge
│   │   ├── expirar/                 # Scheduler cada 1 min -> libera reservas impagas (> 15 min)
│   │   └── notificaciones/          # Consumidor SQS Notificaciones -> envío de correos vía Amazon SES
│   └── frontend/
│       ├── index.html               # Interfaz de conductor (Cognito, mapa 1..60, polling 2s, simular pago)
│       └── admin.html               # Panel de consulta administrativa
├── scripts/
│   ├── build.ps1                    # Empaqueta las 7 Lambdas en build/*.zip con dependencias
│   ├── deploy_frontend.ps1          # Sube el frontend a S3 e invalida la caché de CloudFront
│   ├── smoke_test.ps1               # Prueba E2E asíncrona (Cognito -> SQS -> Polling -> Webhook)
│   └── concurrency_test.ps1         # Prueba de 50 solicitudes simultáneas (1 pendiente_pago / 49 rechazada)
├── .gitignore                       # Exclusión de estado, credenciales, build/ y archivos temporales
└── README.md                        # Documentación del proyecto y guía de despliegue
```

---

## 3. Guía de Despliegue y Flujo DevOps (CI/CD)

El repositorio utiliza **GitFlow** (`feat/*` → `development` → `qa` → `main`) con estado remoto aislado por entorno en **Amazon S3** (`lab09/{dev,qa,prod}/terraform.tfstate`, `use_lockfile = true`) y autenticación **AWS OIDC** en GitHub Actions (sin llaves estáticas).

### Entornos y Diferenciación (`dev`, `qa`, `prod`)

| Parámetro | `dev` (`development`) | `qa` (`qa`) | `prod` (`main`) |
| :--- | :--- | :--- | :--- |
| **RDS PostgreSQL 16** | `db.t4g.micro` (20 GB) | `db.t4g.small` (30 GB) | `db.t4g.medium` (50 GB) |
| **Multi-AZ / RDS Proxy** | `false` / `false` | `true` / `false` | `true` / `true` |
| **Retención Backup / Logs** | `7d` / `7d` | `14d` / `30d` | `35d` / `365d` |
| **Memoria Lambdas** | `256 MB` | `256 MB` | `512 MB` |
| **WAF Rate Limit / API** | `1000` / `50 rps` (`100` burst) | `500` / `100 rps` (`200` burst) | `300` / `100 rps` (`200` burst) |
| **CloudFront / Geo** | `PriceClass_100` (`PE`, `US`) | `PriceClass_100` (`PE`, `US`) | `PriceClass_All` (`PE`) |

### Integración Continua (`pr-plan.yml`)
Cada Pull Request hacia `development`, `qa` o `main` ejecuta automáticamente:
1. Empaquetado de Lambdas (`./scripts/build.ps1`) y verificación de sintaxis Python (`py_compile`).
2. `terraform fmt -check -recursive`, `terraform init -backend=false` y `terraform validate`.
3. **Checkov** global sobre todo el directorio `terraform/`.
4. **OPA / Conftest** validando `policies/security.rego`.
5. **Infracost** con estimación de costos mensuales por separado para `dev`, `qa` y `prod`.

### Despliegue Continuo (`Deploy Infrastructura AWS` — `deploy-dev.yml`)
- **En `push` a `development`, `qa` o `main`:** detecta el entorno destino (`dev`, `qa` o `prod`) y ejecuta `terraform plan` automático vía OIDC con `-var-file="envs/<entorno>.tfvars"`.
- **En `workflow_dispatch` (manual desde GitHub Actions):** permite elegir `environment` (`dev`, `qa` o `prod`), `action` (`plan`, `apply` o `destroy`) y activar `enable_stress_mode` (`db_multi_az=true`, `enable_rds_proxy=true`).

### Pasos Post-Despliegue (`apply`)
1. **Confirmar canales de notificación:**
   - Confirmar la suscripción de correo en **SNS Alertas Ops**.
   - Verificar los correos remitente y destinatario en **Amazon SES** (entorno Sandbox).
2. **Inicializar la Base de Datos (`db-init`, reemplazando `<env>` por `dev`, `qa` o `prod`):**
   ```powershell
   aws lambda invoke --function-name tucochera-<env>-db-init --cli-binary-format raw-in-base64-out --payload '{}' response.json
   Get-Content response.json
   ```
3. **Desplegar el Frontend:**
   ```powershell
   .\scripts\deploy_frontend.ps1
   ```
4. **Validación local rápida (antes de abrir un PR):**
   ```powershell
   .\scripts\build.ps1
   terraform -chdir=terraform fmt -check -recursive
   terraform -chdir=terraform init -backend=false
   terraform -chdir=terraform validate
   ```
5. **Destrucción de recursos al finalizar pruebas:**
   Ejecutar el workflow **`Deploy Infrastructura AWS`** (`deploy-dev.yml`) seleccionando el `environment` correspondiente (`dev`, `qa` o `prod`) y `action = destroy` desde GitHub Actions para eliminar toda la infraestructura de ese entorno y evitar costos.

---

## 4. Contrato de API

Todas las rutas se exponen detrás de CloudFront bajo el prefijo `/api/*`:

| Método | Ruta | Autenticación | Body / Query | Respuesta |
| :--- | :--- | :--- | :--- | :--- |
| `GET` | `/api/sedes` | Pública | — | `200` Lista de las 12 sedes |
| `GET` | `/api/disponibilidad` | Pública | `sede_id`, `inicio`, `fin` | `200` Espacios ocupados/libres |
| `POST` | `/api/reservas` | JWT Cognito | `{ sede_id, espacio_numero, email_cliente, inicio, fin }` | `202 Accepted` `{ reserva_id, estado: "en_cola" }` |
| `GET` | `/api/reservas/{id}` | JWT Cognito | Path `id` | `200` Estado actual para polling |
| `POST` | `/api/pagos/webhook` | `X-Webhook-Secret` | `{ reserva_id, monto, referencia_pago }` | `202 Accepted` |

- **Estados válidos de una reserva en PostgreSQL:** `pendiente_pago`, `confirmada`, `expirada`, `rechazada`.
- **Eventos publicados en EventBridge:** `ReservaPendiente`, `PagoConfirmado`, `ReservaConfirmada`, `ReservaExpirada`.

---

## 5. Contrato de Nombres de Recursos

| Recurso | Dirección en Terraform | Módulo |
| :--- | :--- | :--- |
| **VPC y Subredes** | `aws_vpc.this`, `aws_subnet.app_a/b`, `aws_subnet.db_a/b`, `aws_vpc_endpoint.events` | Red y Seguridad |
| **Security Groups** | `aws_security_group.lambda`, `aws_security_group.rds`, `aws_security_group.vpc_endpoints` | Red y Seguridad |
| **Cognito** | `aws_cognito_user_pool.this`, `aws_cognito_user_pool_client.this` | Autenticación |
| **Base de Datos** | `aws_db_instance.this`, `aws_db_proxy.this` *(opt.)*, `aws_secretsmanager_secret.db` *(opt.)* | Datos |
| **Frontend y WAF** | `aws_s3_bucket.frontend`, `aws_cloudfront_distribution.this`, `aws_wafv2_web_acl.frontend` | Frontend y Borde |
| **Lambdas (7)** | `aws_lambda_function.{disponibilidad,registrar,pagos,confirmar,expirar,notificaciones,db_init}` | Cómputo |
| **Mensajería** | `aws_sqs_queue.reservas`, `aws_sqs_queue.notificaciones`, `aws_cloudwatch_event_bus.this`, `aws_scheduler_schedule.expirar` | Coreografía |
| **API Gateway** | `aws_api_gateway_rest_api.this`, `aws_api_gateway_stage.this`, `aws_api_gateway_authorizer.cognito` | API |
| **Observabilidad y Backup** | `aws_sns_topic.alertas_ops`, `aws_cloudwatch_dashboard.this`, `aws_backup_vault.this`, `aws_backup_plan.rds` | Observabilidad |

---

## 6. Glosario Técnico y Conceptos Clave

- **Remote State con Lockfile (`backend.tf`):** El estado de Terraform se almacena cifrado en Amazon S3 usando `use_lockfile = true` para evitar escrituras simultáneas desde el pipeline o entre integrantes.
- **Coreografía con EventBridge:** Desacopla reservas, pagos, expiraciones y correos mediante eventos de dominio sin depender de un orquestador central.
- **Stateful Security Groups:** Los grupos de seguridad de AWS son *stateful*: el tráfico de respuesta de una conexión permitida se autoriza automáticamente.
- **default_tags y OPA (`security.rego`):** El provider inyecta automáticamente las etiquetas obligatorias (`Project`, `Environment`, `ManagedBy`), verificadas por Conftest en cada PR.

---

## 7. Pruebas del Backend

Los scripts en `scripts/` validan el flujo completo del sistema desplegado:

- **Build (`build.ps1`):** empaqueta las 7 funciones Lambda con `common/` y dependencias (`pg8000`) en `build/*.zip`.
- **Smoke Test (`smoke_test.ps1`):** autentica en Cognito, envía `POST /api/reservas` (`202`), realiza polling en `GET /api/reservas/{id}` hasta `pendiente_pago`, dispara el webhook de pago y valida el estado `confirmada`.
- **Concurrencia (`concurrency_test.ps1`):** lanza 50 solicitudes simultáneas sobre el mismo espacio y horario y verifica exactamente **1 `pendiente_pago`** y **49 `rechazada`**.
- **Base de datos (`db_init`):** inicializa tablas, extensión `btree_gist`, constraint `EXCLUDE USING gist` y las 12 sedes de forma idempotente.