param(
    [Parameter(Mandatory=$true)]
    [string]$ApiUrl
)

$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

$ApiUrl = $ApiUrl.TrimEnd('/')
if (-not $ApiUrl.StartsWith('https://')) {
    throw "ApiUrl must begin with https:// for the Play Store app bundle."
}

& .\setup_flutter.ps1
flutter build appbundle --release --dart-define="API_URL=$ApiUrl"

$source = "build\app\outputs\bundle\release\app-release.aab"
$destination = Join-Path $PSScriptRoot "KulotMessenger-PlayStore.aab"
Copy-Item $source $destination -Force
Write-Host "AAB created:" -ForegroundColor Green
Write-Host $destination
