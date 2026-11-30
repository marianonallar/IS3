<#
.SYNOPSIS
  Crea (o actualiza) toda la infraestructura Azure del proyecto IS3 para QA y PROD.

.DESCRIPTION
  Los nombres coinciden con las variables de azure-pipelines.yaml:
    - Resource Group   rg-is3-<sufijo>
    - ACR              acris3<sufijo>            (Basic, usuario admin habilitado)
    - App Service Plan asp-is3-<sufijo>          (Linux B1, compartido por QA y PROD)
    - Web Apps         is3-back-qa-<sufijo>, is3-back-prod-<sufijo>,
                       is3-front-qa-<sufijo>, is3-front-prod-<sufijo>
    - PostgreSQL       pg-is3-<sufijo> (Flexible, Burstable B1ms) con dos bases: app_qa y app_prod

  Región por defecto: chilecentral (Azure for Students sólo permite chilecentral,
  southafricanorth, northcentralus, canadacentral y newzealandnorth).

  Secretos: DATABASE_URL y JWT_SECRET se cargan como App Settings de cada Web App
  (distintos para QA y PROD). No se guardan en el repo ni en el pipeline.
  El script es idempotente: se puede volver a correr para reaplicar la configuración.

  Contraseña de PostgreSQL: si no se pasa -PgAdminPassword, el script genera una aleatoria
  en cada corrida y la aplica al servidor; sólo queda guardada dentro de DATABASE_URL
  (App Settings). Nadie necesita conocerla.

.EXAMPLE
  ./scripts/provision_azure.ps1
.EXAMPLE
  ./scripts/provision_azure.ps1 -PgAdminPassword (Read-Host -AsSecureString "Password Postgres")
#>
param(
  [SecureString]$PgAdminPassword,
  [string]$SubscriptionId,
  [string]$Region = "chilecentral",
  [string]$Suffix = "nallar"
)

$ErrorActionPreference = 'Stop'

function Invoke-Az {
  # Ejecuta az y corta el script si falla (los comandos nativos no respetan ErrorActionPreference)
  Write-Host "--> az $($args -join ' ')" -ForegroundColor DarkCyan
  $out = & az @args
  if ($LASTEXITCODE -ne 0) { throw "Falló: az $($args -join ' ')" }
  return $out
}

function New-RandomSecret([int]$Length = 48) {
  $bytes = New-Object byte[] $Length
  [System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
  return [Convert]::ToBase64String($bytes)
}

# ---- Nombres (deben coincidir con azure-pipelines.yaml) ----
$rg          = "rg-is3-$Suffix"
$acr         = "acris3$Suffix"
$plan        = "asp-is3-$Suffix"
$backQa      = "is3-back-qa-$Suffix"
$backProd    = "is3-back-prod-$Suffix"
$frontQa     = "is3-front-qa-$Suffix"
$frontProd   = "is3-front-prod-$Suffix"
$pgServer    = "pg-is3-$Suffix"
$pgAdmin     = "is3admin"
$tags        = @("project=IS3", "owner=$Suffix")

if ($PgAdminPassword) {
  $pgPassPlain = [System.Net.NetworkCredential]::new('', $PgAdminPassword).Password
} else {
  # Cumple la política de Azure (mayúscula, minúscula, número y símbolo); sin caracteres problemáticos en URLs
  $pgPassPlain = "Is3-" + ((New-RandomSecret 24) -replace '[+/=]', 'x')
}

# ---- 0) Cuenta y providers ----
Write-Host "[0/6] Verificando sesión de Azure..." -ForegroundColor Yellow
& az account show 1>$null 2>$null
if ($LASTEXITCODE -ne 0) { Invoke-Az login --output none | Out-Null }
if ($SubscriptionId) { Invoke-Az account set --subscription $SubscriptionId | Out-Null }
Invoke-Az account show --query "{suscripcion:name, estado:state}" -o table

foreach ($ns in 'Microsoft.Web', 'Microsoft.ContainerRegistry', 'Microsoft.DBforPostgreSQL') {
  Invoke-Az provider register --namespace $ns --wait | Out-Null
}

# ---- 1) Resource Group ----
Write-Host "[1/6] Resource Group $rg ($Region)" -ForegroundColor Yellow
Invoke-Az group create --name $rg --location $Region --tags @tags -o none

# ---- 2) Azure Container Registry ----
Write-Host "[2/6] ACR $acr" -ForegroundColor Yellow
Invoke-Az acr create --resource-group $rg --name $acr --sku Basic --location $Region --admin-enabled true --tags @tags -o none
$acrServer = Invoke-Az acr show --name $acr --query loginServer -o tsv
$acrUser   = Invoke-Az acr credential show --name $acr --query username -o tsv
$acrPass   = Invoke-Az acr credential show --name $acr --query "passwords[0].value" -o tsv

# ---- 3) App Service Plan ----
Write-Host "[3/6] App Service Plan $plan (Linux B1)" -ForegroundColor Yellow
Invoke-Az appservice plan create --name $plan --resource-group $rg --is-linux --sku B1 --location $Region --tags @tags -o none

# ---- 4) Web Apps (contenedores) ----
Write-Host "[4/6] Web Apps QA/PROD" -ForegroundColor Yellow
$placeholder = "mcr.microsoft.com/appsvc/staticsite:latest"   # se reemplaza en el primer deploy del pipeline
foreach ($app in @($backQa, $backProd, $frontQa, $frontProd)) {
  $exists = & az webapp show --name $app --resource-group $rg --query name -o tsv 2>$null
  if (-not $exists) {
    Invoke-Az webapp create --resource-group $rg --plan $plan --name $app --container-image-name $placeholder --tags @tags -o none
  }
  Invoke-Az webapp config set --resource-group $rg --name $app --always-on true -o none
  Invoke-Az webapp config appsettings set --resource-group $rg --name $app -o none --settings `
    "DOCKER_REGISTRY_SERVER_URL=https://$acrServer" `
    "DOCKER_REGISTRY_SERVER_USERNAME=$acrUser" `
    "DOCKER_REGISTRY_SERVER_PASSWORD=$acrPass"
}

# ---- 5) PostgreSQL Flexible (un servidor, una base por entorno) ----
Write-Host "[5/6] PostgreSQL $pgServer (Burstable B1ms) con bases app_qa y app_prod" -ForegroundColor Yellow
$pgExists = & az postgres flexible-server show --name $pgServer --resource-group $rg --query name -o tsv 2>$null
if (-not $pgExists) {
  # --public-access 0.0.0.0 = permitir sólo servicios de Azure (las Web Apps)
  Invoke-Az postgres flexible-server create --name $pgServer --resource-group $rg --location $Region `
    --admin-user $pgAdmin --admin-password $pgPassPlain `
    --tier Burstable --sku-name Standard_B1ms --storage-size 32 --version 16 `
    --public-access 0.0.0.0 --tags @tags --yes -o none
} else {
  # El servidor ya existe: se reaplica la contraseña para que coincida con DATABASE_URL
  Invoke-Az postgres flexible-server update --name $pgServer --resource-group $rg --admin-password $pgPassPlain -o none
}
foreach ($db in 'app_qa', 'app_prod') {
  Invoke-Az postgres flexible-server db create --resource-group $rg --server-name $pgServer --database-name $db -o none
}
$pgHost = "$pgServer.postgres.database.azure.com"
$pgPassUrl = [uri]::EscapeDataString($pgPassPlain)
$dbUrlQa   = "postgres://${pgAdmin}:$pgPassUrl@${pgHost}:5432/app_qa?sslmode=require"
$dbUrlProd = "postgres://${pgAdmin}:$pgPassUrl@${pgHost}:5432/app_prod?sslmode=require"

# ---- 6) App Settings por entorno ----
Write-Host "[6/6] App Settings QA/PROD" -ForegroundColor Yellow
$backQaUrl   = "https://$backQa.azurewebsites.net"
$backProdUrl = "https://$backProd.azurewebsites.net"

Invoke-Az webapp config appsettings set --resource-group $rg --name $backQa -o none --settings `
  "PORT=8000" "WEBSITES_PORT=8000" "ENV=qa" "DATABASE_URL=$dbUrlQa" "JWT_SECRET=$(New-RandomSecret)"
Invoke-Az webapp config appsettings set --resource-group $rg --name $backProd -o none --settings `
  "PORT=8000" "WEBSITES_PORT=8000" "ENV=production" "DATABASE_URL=$dbUrlProd" "JWT_SECRET=$(New-RandomSecret)"

Invoke-Az webapp config appsettings set --resource-group $rg --name $frontQa -o none --settings `
  "PORT=3000" "WEBSITES_PORT=3000" "RUNTIME_PUBLIC_API_URL=$backQaUrl" "NEXT_PUBLIC_API_URL=$backQaUrl" "INTERNAL_API=$backQaUrl"
Invoke-Az webapp config appsettings set --resource-group $rg --name $frontProd -o none --settings `
  "PORT=3000" "WEBSITES_PORT=3000" "RUNTIME_PUBLIC_API_URL=$backProdUrl" "NEXT_PUBLIC_API_URL=$backProdUrl" "INTERNAL_API=$backProdUrl"

Write-Host ""
Write-Host "Infraestructura lista en $Region." -ForegroundColor Green
Write-Host "  ACR:            $acrServer (usuario: $acrUser)"
Write-Host "  Backend QA:     $backQaUrl/health"
Write-Host "  Backend PROD:   $backProdUrl/health"
Write-Host "  Frontend QA:    https://$frontQa.azurewebsites.net"
Write-Host "  Frontend PROD:  https://$frontProd.azurewebsites.net"
Write-Host ""
Write-Host "Para el secreto ACR_PASSWORD del pipeline:" -ForegroundColor Yellow
Write-Host "  az acr credential show --name $acr --query 'passwords[0].value' -o tsv"
Write-Host "Para ahorrar crédito cuando no se use: ./scripts/teardown_azure.ps1" -ForegroundColor Yellow
