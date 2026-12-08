param(
    [Parameter(Mandatory = $true)]
    [string]$BaseUrl,

    [Parameter(Mandatory = $true)]
    [string]$ClientId,

    [Parameter(Mandatory = $true)]
    [string]$Usuario,

    [Parameter(Mandatory = $true)]
    [string]$Clave,

    [Parameter(Mandatory = $true)]
    [string]$WebhookSecret,

    [string]$Region = "us-east-2",
    [int]$SedeId = 1,
    [int]$EspacioNumero = 1
)

$ErrorActionPreference = "Stop"
$BaseUrl = $BaseUrl.TrimEnd("/")

$sedes = Invoke-RestMethod -Uri "$BaseUrl/api/sedes" -Method Get
if (-not $sedes.sedes -or $sedes.sedes.Count -eq 0) {
    throw "GET /api/sedes no devolvio sedes"
}
Write-Host "[OK] GET /api/sedes: $($sedes.sedes.Count) sedes" -ForegroundColor Green

$consultaInicio = [DateTime]::UtcNow.AddDays(2).ToString("yyyy-MM-ddTHH:mm:ssZ")
$consultaFin = [DateTime]::UtcNow.AddDays(2).AddHours(1).ToString("yyyy-MM-ddTHH:mm:ssZ")
$consulta = "$BaseUrl/api/disponibilidad?sede_id=$SedeId&inicio=$([uri]::EscapeDataString($consultaInicio))&fin=$([uri]::EscapeDataString($consultaFin))"
$disponibilidad = Invoke-RestMethod -Uri $consulta -Method Get
if ($null -eq $disponibilidad.disponibles -or $disponibilidad.disponibles -lt 0) {
    throw "GET /api/disponibilidad devolvio una respuesta invalida"
}
Write-Host "[OK] GET /api/disponibilidad: $($disponibilidad.disponibles) espacios libres" -ForegroundColor Green

function Obtener-Token {
    $cuerpo = @{
        AuthFlow       = "USER_PASSWORD_AUTH"
        ClientId       = $ClientId
        AuthParameters = @{ USERNAME = $Usuario; PASSWORD = $Clave }
    } | ConvertTo-Json -Compress

    $respuesta = Invoke-RestMethod `
        -Uri "https://cognito-idp.$Region.amazonaws.com/" `
        -Method Post `
        -ContentType "application/x-amz-json-1.1" `
        -Headers @{ "X-Amz-Target" = "AWSCognitoIdentityProviderService.InitiateAuth" } `
        -Body $cuerpo

    return $respuesta.AuthenticationResult.IdToken
}

function Esperar-Estado {
    param(
        [string]$ReservaId,
        [string]$Esperado,
        [hashtable]$Cabeceras
    )

    for ($i = 0; $i -lt 30; $i++) {
        $reserva = Invoke-RestMethod `
            -Uri "$BaseUrl/api/reservas/$ReservaId" `
            -Method Get `
            -Headers $Cabeceras

        if ($reserva.estado -eq $Esperado) {
            return $reserva
        }

        Start-Sleep -Seconds 2
    }

    throw "La reserva no llego al estado $Esperado."
}

Write-Host "`n=== SMOKE TEST ===" -ForegroundColor Cyan

try {
    $token = Obtener-Token

    if (-not $token) {
        throw "Cognito no devolvio un IdToken."
    }

    Write-Host "[OK] Login en Cognito" -ForegroundColor Green
    $cabeceras = @{ Authorization = $token }

    $inicio = [DateTime]::UtcNow.AddDays(2)
    $fin = $inicio.AddHours(1)

    $cuerpo = @{
        sede_id        = $SedeId
        espacio_numero = $EspacioNumero
        email_cliente  = $Usuario
        inicio         = $inicio.ToString("yyyy-MM-ddTHH:mm:ssZ")
        fin            = $fin.ToString("yyyy-MM-ddTHH:mm:ssZ")
    } | ConvertTo-Json

    $respuesta = Invoke-WebRequest `
        -Uri "$BaseUrl/api/reservas" `
        -Method Post `
        -Headers $cabeceras `
        -ContentType "application/json" `
        -Body $cuerpo `
        -UseBasicParsing

    if ($respuesta.StatusCode -ne 202) {
        throw "Se esperaba 202 y llego $($respuesta.StatusCode)."
    }

    $reservaId = ($respuesta.Content | ConvertFrom-Json).reserva_id

    if (-not $reservaId) {
        throw "La respuesta no contiene reserva_id."
    }

    Write-Host "[OK] POST /api/reservas -> 202 (reserva $reservaId)" -ForegroundColor Green

    Esperar-Estado -ReservaId $reservaId -Esperado "pendiente_pago" -Cabeceras $cabeceras | Out-Null
    Write-Host "[OK] Reserva en pendiente_pago" -ForegroundColor Green

    $pago = @{
        reserva_id      = $reservaId
        monto           = 20
        referencia_pago = "SMOKE-$reservaId"
    } | ConvertTo-Json

    $webhook = Invoke-WebRequest `
        -Uri "$BaseUrl/api/pagos/webhook" `
        -Method Post `
        -Headers @{ "X-Webhook-Secret" = $WebhookSecret } `
        -ContentType "application/json" `
        -Body $pago `
        -UseBasicParsing

    if ($webhook.StatusCode -ne 202) {
        throw "El webhook devolvio $($webhook.StatusCode) y se esperaba 202."
    }

    Write-Host "[OK] POST /api/pagos/webhook -> 202" -ForegroundColor Green

    Esperar-Estado -ReservaId $reservaId -Esperado "confirmada" -Cabeceras $cabeceras | Out-Null
    Write-Host "[OK] Reserva confirmada" -ForegroundColor Green
}
catch {
    Write-Host "[ERROR] $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}

Write-Host "`nSmoke test completado correctamente." -ForegroundColor Green