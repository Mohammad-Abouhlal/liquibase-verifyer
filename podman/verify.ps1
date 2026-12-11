# Podman-Variante (Windows PowerShell): fuehrt die Liquibase-Migrationen gegen ein Wegwerf-Oracle aus.
# Aufruf: .\verify.ps1 [verify|update|reset|stop]
param(
    [ValidateSet("verify", "update", "reset", "stop")]
    [string]$Command = "verify",
    [string]$Contexts = $(if ($env:LIQUIBASE_CONTEXTS) { $env:LIQUIBASE_CONTEXTS } else { "demo" })
)
# "Continue": podman schreibt Fortschritt nach stderr, das darf kein Abbruch sein. Exit-Codes pruefen wir selbst.
$ErrorActionPreference = "Continue"
Set-Location $PSScriptRoot

$Name = "lbv-oracle"
$Net = "lbv-net"
$OracleImage = if ($env:ORACLE_IMAGE) { $env:ORACLE_IMAGE } else { "docker.io/gvenzl/oracle-xe:21-slim-faststart" }
$LbImage = if ($env:LIQUIBASE_IMAGE) { $env:LIQUIBASE_IMAGE } else { "docker.io/liquibase/liquibase:4.31.1" }
$Root = ((Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path) -replace '\\', '/'
$Here = $PSScriptRoot -replace '\\', '/'
$M2 = Join-Path $HOME ".m2\repository"

$LbArgs = @(
    "--search-path=/changelog,/extra",
    "--changelog-file=db/changelog/db.changelog-master.yaml",
    "--url=jdbc:oracle:thin:@//${Name}:1521/XEPDB1",
    "--username=LBTEST",
    "--password=LbTest2026",
    "--contexts=$Contexts"
)

function Invoke-Podman {
    & podman @args
    if ($LASTEXITCODE -ne 0) { throw "podman $($args[0]) fehlgeschlagen (Exit $LASTEXITCODE)" }
}
function Test-Podman { & podman @args *> $null; return ($LASTEXITCODE -eq 0) }

function Invoke-Lb {
    Invoke-Podman run --rm --network $Net `
        -v "${Root}/src/main/resources:/changelog:ro,z" `
        -v "${Here}/work/extra:/extra:ro,z" `
        -v "${Here}/work/lib/ojdbc11.jar:/liquibase/lib/ojdbc11.jar:ro,z" `
        $LbImage @LbArgs @args
}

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
        if (-not $jar) { Write-Host "Hinweis: spring-batch-core.jar nicht gefunden - nur noetig, wenn der Changelog das Spring-Batch-Schema einbindet."; return }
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

function Reset-Db {
    & podman rm -f $Name *> $null
    & podman network rm -f $Net *> $null
    $global:LASTEXITCODE = 0
}

function Start-Db {
    if (-not (Test-Podman network exists $Net)) { Invoke-Podman network create $Net | Out-Null }
    if (Test-Podman container exists $Name) {
        Invoke-Podman start $Name | Out-Null
    } else {
        Invoke-Podman run -d --name $Name --network $Net -p 1522:1521 `
            -e ORACLE_PASSWORD=verify -e APP_USER=LBTEST -e APP_USER_PASSWORD=LbTest2026 `
            $OracleImage | Out-Null
    }
    Write-Host "Warte auf Oracle (erster Start 1-3 Minuten) ..."
    for ($i = 0; $i -lt 72; $i++) {
        if (Test-Podman exec $Name healthcheck.sh) { Write-Host "Oracle ist bereit."; return }
        Start-Sleep -Seconds 5
    }
    & podman logs --tail 50 $Name
    throw "Timeout beim Warten auf Oracle."
}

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
    "stop"   { Invoke-Podman stop $Name }
}

