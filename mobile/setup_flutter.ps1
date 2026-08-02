$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
    throw "Flutter was not found in PATH. Install Flutter, reopen PowerShell, then run this script again."
}

$backup = Join-Path $env:TEMP ("kulot_messenger_backup_" + [guid]::NewGuid().ToString())
New-Item -ItemType Directory -Path $backup | Out-Null
Copy-Item "pubspec.yaml" (Join-Path $backup "pubspec.yaml")
Copy-Item "analysis_options.yaml" (Join-Path $backup "analysis_options.yaml")
Copy-Item "lib" (Join-Path $backup "lib") -Recurse

flutter create --platforms=android --org com.kulot --project-name kulot_messenger .

Copy-Item (Join-Path $backup "pubspec.yaml") "pubspec.yaml" -Force
Copy-Item (Join-Path $backup "analysis_options.yaml") "analysis_options.yaml" -Force
if (Test-Path "lib") { Remove-Item "lib" -Recurse -Force }
Copy-Item (Join-Path $backup "lib") "lib" -Recurse
Remove-Item $backup -Recurse -Force

Copy-Item "android_manifest.xml" "android\app\src\main\AndroidManifest.xml" -Force
flutter pub get

Write-Host "Flutter project is ready." -ForegroundColor Green
Write-Host "Run: flutter run"
