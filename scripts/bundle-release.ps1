<#
.SYNOPSIS
    Bundles BillMate Flutter Desktop App, Backend API, and Database scripts into a standalone distribution folder.
#>
param(
    [string]$Configuration = "Release",
    [switch]$BuildInstaller
)

$ErrorActionPreference = "Stop"
$RootDir = Split-Path -Parent $PSScriptRoot
$DistDir = Join-Path $RootDir "dist"
$FlutterDir = Join-Path $RootDir "src\BillMate.Flutter"

if (Test-Path $DistDir) {
    Get-Process -Name "billmate_pos", "BillMate.Api" -ErrorAction SilentlyContinue | Stop-Process -Force
    Start-Sleep -Milliseconds 500
    Remove-Item -Recurse -Force $DistDir
}
New-Item -ItemType Directory -Path "$DistDir\api" -Force | Out-Null
New-Item -ItemType Directory -Path "$DistDir\db" -Force | Out-Null

Write-Host "[1/4] Publishing BillMate.Api (self-contained win-x64)..." -ForegroundColor Yellow
dotnet publish "$RootDir\src\BillMate.Api\BillMate.Api.csproj" `
    -c $Configuration `
    -r win-x64 `
    --self-contained true `
    -p:PublishSingleFile=true `
    -p:IncludeNativeLibrariesForSelfExtract=true `
    -o "$DistDir\api"
if ($LASTEXITCODE -ne 0) { throw "Failed to publish BillMate.Api" }

Write-Host "[2/4] Building Flutter Windows Desktop..." -ForegroundColor Yellow
Push-Location $FlutterDir
try {
    flutter pub get
    flutter build windows --release
    Copy-Item -Recurse -Force "build\windows\x64\runner\Release\*" $DistDir
} finally {
    Pop-Location
}

Write-Host "[3/4] Packaging database scripts..." -ForegroundColor Yellow
Copy-Item "$RootDir\scripts\seed-demo-data.sql" -Destination "$DistDir\db\" -Force
Copy-Item "$RootDir\scripts\init-prod-db.ps1" -Destination "$DistDir\db\" -Force

Write-Host "[4/4] Bundle completed at: $DistDir" -ForegroundColor Green

if ($BuildInstaller) {
    $Iscc = @(
        "C:\Program Files (x86)\Inno Setup 6\ISCC.exe",
        "C:\Program Files\Inno Setup 6\ISCC.exe"
    ) | Where-Object { Test-Path $_ } | Select-Object -First 1

    if ($Iscc) {
        & $Iscc "$RootDir\scripts\installer.iss"
    } else {
        Write-Warning "Inno Setup (ISCC.exe) not found."
    }
}
