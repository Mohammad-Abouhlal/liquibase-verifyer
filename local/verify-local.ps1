# Startet Oracle-Slim (Docker ODER Podman) und fuehrt Liquibase LOKAL (Jars aus ~/.m2) dagegen aus.
# Beispiel:
#   .\verify-local.ps1 -ProjectDir C:\Pfad\Project -Changelog liquibase/master.xml
# Weitere: -Reset (Container neu), -Keep (Container nach dem Test behalten), -Contexts demo
param(
    [string]$ProjectDir = ".",
    [string]$Changelog = "liquibase/master.xml",
    [string]$SearchPath = "src/main/resources",
    [string]$Contexts = "",
    [string]$Image = $(if ($env:ORACLE_IMAGE) { $env:ORACLE_IMAGE } else { "docker.io/gvenzl/oracle-xe:21-slim-faststart" }),
    [switch]$Reset,
    [switch]$Keep
)
$ErrorActionPreference = "Continue"
Set-Location $PSScriptRoot

$Engine = if (Get-Command podman -ErrorAction SilentlyContinue) { "podman" }
          elseif (Get-Command docker -ErrorAction SilentlyContinue) { "docker" }
          else { throw "Weder podman noch docker gefunden." }
Write-Host "Container-Engine: $Engine"

$Name = "lbv-oracle-local"
$Port = 1522
$User = "LBTEST"
$Pass = "LbTest2026"
$Url = "jdbc:oracle:thin:@//localhost:${Port}/XEPDB1"

function Test-Engine { & $Engine @args *> $null; return ($LASTEXITCODE -eq 0) }

if ($Reset) { & $Engine rm -f $Name *> $null }

if (Test-Engine container inspect $Name) {
    & $Engine start $Name | Out-Null
} else {
    & $Engine run -d --name $Name -p "${Port}:1521" `
        -e ORACLE_PASSWORD=verify -e APP_USER=$User -e APP_USER_PASSWORD=$Pass $Image | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Oracle-Container konnte nicht gestartet werden (Image lokal vorhanden? $Image)" }
}

Write-Host "Warte auf Oracle (erster Start 1-3 Minuten) ..."
$ready = $false
for ($i = 0; $i -lt 72; $i++) {
    if (Test-Engine exec $Name healthcheck.sh) { $ready = $true; break }
    Start-Sleep -Seconds 5
}
if (-not $ready) { & $Engine logs --tail 50 $Name; throw "Timeout beim Warten auf Oracle." }
Write-Host "Oracle ist bereit: $Url"

$common = @{ ProjectDir = $ProjectDir; Changelog = $Changelog; SearchPath = $SearchPath
             Url = $Url; Username = $User; Password = $Pass; Contexts = $Contexts }

$ok = $true
Write-Host "== Lauf 1: update ==";                              & .\run-liquibase.ps1 @common -Command update;  if ($LASTEXITCODE -ne 0) { $ok = $false }
if ($ok) { Write-Host "== Lauf 2: update (darf nichts mehr tun) =="; & .\run-liquibase.ps1 @common -Command update;  if ($LASTEXITCODE -ne 0) { $ok = $false } }
if ($ok) { Write-Host "== history ==";                          & .\run-liquibase.ps1 @common -Command history }

if (-not $Keep) { & $Engine rm -f $Name *> $null; Write-Host "Container entfernt." }
if ($ok) { Write-Host "OK: Migrationen fehlerfrei ausgefuehrt." } else { Write-Host "FEHLER: siehe Ausgabe oben."; exit 1 }

