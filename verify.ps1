# Fuehrt die Liquibase-Migrationen gegen ein Wegwerf-Oracle (Docker) aus.
# Aufruf: .\verify.ps1 [verify|update|reset|stop]
param(
    [ValidateSet("verify", "update", "reset", "stop")]
    [string]$Command = "verify",
    [string]$Contexts = $(if ($env:LIQUIBASE_CONTEXTS) { $env:LIQUIBASE_CONTEXTS } else { "demo" })
)
$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

$M2 = Join-Path $HOME ".m2\repository"
$LbArgs = @(
    "--search-path=/changelog,/extra",
    "--changelog-file=db/changelog/db.changelog-master.yaml",
    "--url=jdbc:oracle:thin:@//oracle:1521/XEPDB1",
    "--username=LBTEST",
    "--password=LbTest2026",
    "--contexts=$Contexts"
)

function Invoke-Docker {
    & docker compose -f docker-compose.yml @args
    if ($LASTEXITCODE -ne 0) { throw "docker compose fehlgeschlagen (Exit $LASTEXITCODE)" }
}
function Invoke-Lb { Invoke-Docker --profile tools run --rm liquibase @LbArgs @args }

function Initialize-Work {
    New-Item -ItemType Directory -Force work\lib, work\extra | Out-Null
    if (-not (Test-Path work\lib\ojdbc11.jar)) {
        $jar = Get-ChildItem "$M2\com\oracle\database\jdbc\ojdbc11" -Recurse -Filter "ojdbc11-*.jar" -ErrorAction SilentlyContinue |
            Sort-Object LastWriteTime | Select-Object -Last 1
        if ($jar) {
            Copy-Item $jar.FullName work\lib\ojdbc11.jar
        } else {
            Write-Host "ojdbc11.jar nicht in ~/.m2 - lade von Maven Central ..."
            Invoke-WebRequest -UseBasicParsing -OutFile work\lib\ojdbc11.jar `
                -Uri "https://repo1.maven.org/maven2/com/oracle/database/jdbc/ojdbc11/23.5.0.24.07/ojdbc11-23.5.0.24.07.jar"
        }
    }
    $schema = "work\extra\org\springframework\batch\core\schema-oracle.sql"
    if (-not (Test-Path $schema)) {
        $jar = Get-ChildItem "$M2\org\springframework\batch\spring-batch-core" -Recurse -Filter "spring-batch-core-*.jar" -ErrorAction SilentlyContinue |
            Sort-Object LastWriteTime | Select-Object -Last 1
        if (-not $jar) { throw "spring-batch-core.jar nicht in ~/.m2 gefunden. Zuerst im Projektroot: .\mvnw.cmd -q compile" }
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $zip = [System.IO.Compression.ZipFile]::OpenRead($jar.FullName)
        try {
            $entry = $zip.GetEntry("org/springframework/batch/core/schema-oracle.sql")
            if (-not $entry) { throw "schema-oracle.sql nicht in $($jar.Name) gefunden" }
            New-Item -ItemType Directory -Force (Split-Path $schema) | Out-Null
            [System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, (Join-Path $PSScriptRoot $schema), $true)
        } finally { $zip.Dispose() }
    }
}

function Start-Db { Invoke-Docker up -d --wait oracle }
function Reset-Db { Invoke-Docker down -v --remove-orphans }

switch ($Command) {
    "verify" {
        Initialize-Work; Reset-Db; Start-Db
        Write-Host "== Lauf 1: update auf leerem Schema =="; Invoke-Lb update
        Write-Host "== Lauf 2: update erneut (darf nichts mehr ausfuehren) =="; Invoke-Lb update
        Write-Host "== Ausgefuehrte Changesets =="; Invoke-Lb history
        Write-Host "OK: alle Migrationen syntaktisch und logisch ausfuehrbar."
    }
    "update" { Initialize-Work; Start-Db; Invoke-Lb update }
    "reset"  { Reset-Db }
    "stop"   { Invoke-Docker stop }
}

