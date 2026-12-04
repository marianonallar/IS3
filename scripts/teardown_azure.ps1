<#
.SYNOPSIS
  Borra TODA la infraestructura Azure de IS3 (Resource Group completo) para no consumir crédito.
  Se recrea en minutos con ./scripts/provision_azure.ps1. Los datos de la base se pierden.
#>
param(
  [string]$Suffix = "nallar"
)

$rg = "rg-is3-$Suffix"
$confirm = Read-Host "Se va a BORRAR el resource group '$rg' con todo su contenido (Web Apps, ACR, PostgreSQL). Escribí el nombre para confirmar"
if ($confirm -ne $rg) { Write-Host "Cancelado."; exit 1 }

az group delete --name $rg --yes --no-wait
if ($LASTEXITCODE -ne 0) { throw "No se pudo iniciar el borrado de $rg" }
Write-Host "Borrado de $rg iniciado (tarda unos minutos). Verificá en el portal: Grupos de recursos." -ForegroundColor Green
