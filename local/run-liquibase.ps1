# Fuehrt Liquibase OHNE Docker/Podman aus, mit den Jars aus ~/.m2 (Maven-Projekt, das Liquibase bereits nutzt).
# Beispiel:
#   .\run-liquibase.ps1 -ProjectDir C:\Pfad\Project -Changelog liquibase/master.xml `
#       -Url "jdbc:oracle:thin:@//localhost:1521/XEPDB1" -Username LBTEST
# Voraussetzung: Maven-Projekt (pom.xml) mit liquibase-core und Oracle-Treiber; Jars liegen schon in ~/.m2.
param(
    [string]$ProjectDir = ".",
    [string]$Changelog = "liquibase/master.xml",           # relativ zu SearchPath
    [string]$SearchPath = "src/main/resources",            # relativ zu ProjectDir (oder absolut)
    [Parameter(Mandatory = $true)][string]$Url,
    [Parameter(Mandatory = $true)][string]$Username,
    [string]$Password = "",
    [string]$Contexts = "",
    [string]$Command = "update"                            # update | history | status | validate | update-sql ...
)
$ErrorActionPreference = "Stop"

$Project = (Resolve-Path $ProjectDir).Path
if (-not (Test-Path (Join-Path $Project "pom.xml"))) { throw "Keine pom.xml in $Project" }
$Search = if ([IO.Path]::IsPathRooted($SearchPath)) { $SearchPath } else { Join-Path $Project $SearchPath }
if (-not (Test-Path $Search)) { throw "SearchPath nicht gefunden: $Search" }

if ([string]::IsNullOrEmpty($Password)) {
    $secure = Read-Host "Passwort fuer $Username" -AsSecureString
    $Password = [Runtime.InteropServices.Marshal]::PtrToStringBSTR([Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure))
}

Push-Location $Project
try {
    $mvn = if (Test-Path ".\mvnw.cmd") { ".\mvnw.cmd" } else { "mvn" }
    $cpFile = Join-Path $Project "target\lb-classpath.txt"
    New-Item -ItemType Directory -Force (Split-Path $cpFile) | Out-Null
    Write-Host "Ermittle Classpath offline aus ~/.m2 ..."
    & $mvn -o -q dependency:build-classpath "-Dmdep.outputFile=$cpFile" "-Dmdep.includeScope=runtime"
    if ($LASTEXITCODE -ne 0) {
        throw "Classpath konnte nicht offline ermittelt werden (maven-dependency-plugin fehlt evtl. in ~/.m2). Siehe Hinweis in der Anleitung."
    }
    $cp = (Get-Content $cpFile -Raw).Trim()

    $lbArgs = @(
        "--search-path=$Search",
        "--changelog-file=$Changelog",
        "--url=$Url",
        "--username=$Username",
        "--password=$Password"
    )
    if ($Contexts) { $lbArgs += "--contexts=$Contexts" }

    & java -cp "$cp" liquibase.integration.commandline.LiquibaseCommandLine @lbArgs $Command
    exit $LASTEXITCODE
}
finally {
    Pop-Location
    $Password = $null
}

