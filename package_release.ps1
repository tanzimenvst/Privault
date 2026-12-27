<#
.SYNOPSIS
    Packages the compiled Android APK and Windows Release folder into
    releases\Privault_v<version>.zip using the version defined in pubspec.yaml.
.EXAMPLE
    .\package_release.ps1
    .\package_release.ps1 -BuildFirst
#>
param(
    [switch]$BuildFirst
)

$ErrorActionPreference = 'Stop'

# Read version from pubspec.yaml (e.g. "version: 1.0.0+1" -> "1.0.0")
$pubspec = Get-Content -Path 'pubspec.yaml' -Raw
if ($pubspec -notmatch '(?m)^version:\s*([0-9]+\.[0-9]+\.[0-9]+)') {
    throw 'Could not parse version from pubspec.yaml'
}
$version = $Matches[1]

if ($BuildFirst) {
    $env:Path = "C:\dev\flutter\bin;C:\dev\jdk17\bin;C:\dev\android-sdk\platform-tools;$env:Path"
    $env:JAVA_HOME = 'C:\dev\jdk17'
    $env:ANDROID_HOME = 'C:\dev\android-sdk'
    $env:ANDROID_SDK_ROOT = 'C:\dev\android-sdk'

    Write-Host "Building Windows release..." -ForegroundColor Cyan
    flutter build windows --release
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    Write-Host "Building Android APK release..." -ForegroundColor Cyan
    flutter build apk --release
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
}

$versionedApkName = "Privault_v$version.apk"
$apkPath = "build\app\outputs\flutter-apk\$versionedApkName"
if (-not (Test-Path $apkPath)) {
    $apkPath = 'build\app\outputs\flutter-apk\app-release.apk'
}
$winReleaseDir = 'build\windows\x64\runner\Release'

if (-not (Test-Path $apkPath)) {
    throw "Missing release APK. Run 'flutter build apk --release' first (or pass -BuildFirst)."
}
if (-not (Test-Path "$winReleaseDir\privault.exe")) {
    throw "Missing $winReleaseDir\privault.exe. Run 'flutter build windows --release' first (or pass -BuildFirst)."
}

$releasesDir = 'releases'
$zipPath = Join-Path $releasesDir "Privault_v$version.zip"
$stagingDir = Join-Path $env:TEMP "privault_stage_$version"

New-Item -ItemType Directory -Force -Path $releasesDir | Out-Null
if (Test-Path $stagingDir) { Remove-Item $stagingDir -Recurse -Force }
New-Item -ItemType Directory -Force -Path (Join-Path $stagingDir 'Privault_Windows') | Out-Null

# Stage Privault_v<version>.apk and Privault_Windows\*
Copy-Item -Path $apkPath -Destination (Join-Path $stagingDir $versionedApkName) -Force
Copy-Item -Path "$winReleaseDir\*" -Destination (Join-Path $stagingDir 'Privault_Windows') -Recurse -Force

if (Test-Path $zipPath) { Remove-Item $zipPath -Force }
Compress-Archive -Path "$stagingDir\*" -DestinationPath $zipPath -CompressionLevel Optimal
Remove-Item $stagingDir -Recurse -Force

$sizeMB = [math]::Round((Get-Item $zipPath).Length / 1MB, 2)
Write-Host "Created $zipPath ($sizeMB MB)" -ForegroundColor Green
