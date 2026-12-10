param(
    [string]$Bucket,
    [string]$DistributionId,
    [string]$ClientId,
    [string]$Region = "us-east-2"
)

$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $repoRoot

if (-not $Bucket) {
    $Bucket = terraform -chdir=terraform output -raw frontend_bucket_name
}

if (-not $DistributionId) {
    $DistributionId = terraform -chdir=terraform output -raw cloudfront_distribution_id
}

if (-not $ClientId) {
    $ClientId = terraform -chdir=terraform output -raw cognito_client_id
}

if (-not $Bucket -or -not $DistributionId -or -not $ClientId) {
    throw "No se pudieron obtener el bucket, la distribucion o el client id. Ejecuta terraform apply primero."
}

Write-Host "Subiendo frontend a s3://$Bucket ..."
aws s3 sync app/frontend "s3://$Bucket" --delete

$config = Join-Path ([System.IO.Path]::GetTempPath()) "config.js"
"window.CONFIG = { region: `"$Region`", clientId: `"$ClientId`" };" | Set-Content -Path $config -Encoding ascii
aws s3 cp $config "s3://$Bucket/config.js" --content-type "application/javascript" --cache-control "no-cache"
Remove-Item $config -Force

Write-Host "Invalidando CloudFront ($DistributionId) ..."
aws cloudfront create-invalidation --distribution-id $DistributionId --paths "/*"

Write-Host "Listo."