param(
    [Parameter(Mandatory = $true)]
    [string]$BaseUrl,

    [Parameter(Mandatory = $true)]
    [string]$ClientId,

    [Parameter(Mandatory = $true)]
    [string]$Usuario,

    [Parameter(Mandatory = $true)]
    [string]$Clave,

    [string]$Region = "us-east-2",
    [int]$SedeId = 1,
    [int]$EspacioNumero = 1,
    [int]$Total = 50
)

$ErrorActionPreference = "Stop"
$BaseUrl = $BaseUrl.TrimEnd("/")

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

try {
    $token = Obtener-Token

    if (-not $token) {
        throw "Cognito no devolvio un IdToken."
    }
}
catch {
    Write-Host "[ERROR] Login en Cognito: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}

$inicio = [DateTime]::UtcNow.AddDays(4)
$fin = $inicio.AddHours(1)
$inicioTexto = $inicio.ToString("yyyy-MM-ddTHH:mm:ssZ")
$finTexto = $fin.ToString("yyyy-MM-ddTHH:mm:ssZ")

Write-Host "Enviando $Total solicitudes simultaneas al espacio $EspacioNumero de la sede $SedeId..."

$trabajos = for ($i = 1; $i -le $Total; $i++) {
    Start-Job -ArgumentList @(
        $BaseUrl,
        $token,
        $SedeId,
        $EspacioNumero,
        $Usuario,
        $inicioTexto,
        $finTexto
    ) -ScriptBlock {
        param($url, $token, $sede, $espacio, $email, $inicio, $fin)

        $cuerpo = @{
            sede_id        = $sede
            espacio_numero = $espacio
            email_cliente  = $email
            inicio         = $inicio
            fin            = $fin
        } | ConvertTo-Json -Compress

        try {
            $respuesta = Invoke-WebRequest `
                -Uri "$url/api/reservas" `
                -Method Post `
                -Headers @{ Authorization = $token } `
                -ContentType "application/json" `
                -Body $cuerpo `
                -UseBasicParsing

            [pscustomobject]@{
                Estado    = [int]$respuesta.StatusCode
                ReservaId = ($respuesta.Content | ConvertFrom-Json).reserva_id
            }
        }
        catch {
            $codigo = 0

            if ($_.Exception.Response) {
                try {
                    $codigo = [int]$_.Exception.Response.StatusCode
                }
                catch {}
            }

            [pscustomobject]@{
                Estado    = $codigo
                ReservaId = $null
            }
        }
    }
}

Wait-Job -Job $trabajos | Out-Null
$resultados = @(
    foreach ($trabajo in $trabajos) {
        Receive-Job -Job $trabajo
    }
)
Remove-Job -Job $trabajos -Force

$aceptadas = @($resultados | Where-Object { $_.Estado -eq 202 })
$ids = @($aceptadas | ForEach-Object { $_.ReservaId })
$cabeceras = @{ Authorization = $token }
$estados = @{}
$limite = (Get-Date).AddSeconds(90)

while ($estados.Count -lt $ids.Count -and (Get-Date) -lt $limite) {
    foreach ($id in $ids) {
        if ($estados.ContainsKey($id)) {
            continue
        }

        $reserva = Invoke-RestMethod `
            -Uri "$BaseUrl/api/reservas/$id" `
            -Method Get `
            -Headers $cabeceras

        if ($reserva.estado -ne "en_cola") {
            $estados[$id] = $reserva.estado
        }
    }

    Start-Sleep -Seconds 2
}

$pendientes = @($estados.Values | Where-Object { $_ -eq "pendiente_pago" }).Count
$rechazadas = @($estados.Values | Where-Object { $_ -eq "rechazada" }).Count
$sinResolver = $ids.Count - $estados.Count

Write-Host "`n=== RESULTADOS ===" -ForegroundColor Cyan
Write-Host "Solicitudes enviadas: $Total"
Write-Host "Aceptadas con 202: $($aceptadas.Count)"
Write-Host "pendiente_pago: $pendientes"
Write-Host "rechazada: $rechazadas"
Write-Host "Sin resolver: $sinResolver"

if ($aceptadas.Count -ne $Total) {
    Write-Host "FALLO: no todas las solicitudes devolvieron 202." -ForegroundColor Red
    exit 1
}

if ($pendientes -ne 1 -or $rechazadas -ne ($Total - 1)) {
    Write-Host "FALLO: se esperaba 1 pendiente_pago y $($Total - 1) rechazada." -ForegroundColor Red
    exit 1
}

Write-Host "OK: 1 pendiente_pago y $($Total - 1) rechazada." -ForegroundColor Green