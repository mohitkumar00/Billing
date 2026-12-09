<#
.SYNOPSIS
    Builds the BillMate Flutter Android application (.apk / .aab) for mobile and handheld POS devices.
#>
param(
    [ValidateSet("Debug", "Release")]
    [string]$Configuration = "Release",

    [ValidateSet("apk", "aab")]
    [string]$PackageFormat = "apk",

    [string]$OutputPath = "artifacts\android"
)

$ErrorActionPreference = "Stop"
$repoRoot = (Resolve-Path "$PSScriptRoot\..").Path
$flutterDir = Join-Path $repoRoot "src\BillMate.Flutter"
$absOutput = if ([System.IO.Path]::IsPathRooted($OutputPath)) {
    [System.IO.Path]::GetFullPath($OutputPath)
} else {
    [System.IO.Path]::GetFullPath((Join-Path $repoRoot $OutputPath))
}

New-Item -ItemType Directory -Force -Path $absOutput | Out-Null

Push-Location $flutterDir
try {
    flutter pub get
    $modeFlag = if ($Configuration -eq "Debug") { "--debug" } else { "--release" }
    if ($PackageFormat -eq "aab") {
        flutter build appbundle $modeFlag
        Copy-Item -Force "build\app\outputs\bundle\release\app-release.aab" $absOutput
    } else {
        flutter build apk $modeFlag
        $apkName = if ($Configuration -eq "Debug") { "app-debug.apk" } else { "app-release.apk" }
        Copy-Item -Force "build\app\outputs\flutter-apk\$apkName" $absOutput
    }
} finally {
    Pop-Location
}

Write-Host "Android build output copied to: $absOutput" -ForegroundColor Green
