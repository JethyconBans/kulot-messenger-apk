param(
    [Parameter(Mandatory=$true)]
    [string]$ApiUrl
)

$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

$ApiUrl = $ApiUrl.TrimEnd('/')
if (-not $ApiUrl.StartsWith('https://')) {
    throw "ApiUrl must begin with https:// for the internet APK."
}

& .\setup_flutter.ps1
flutter build apk --release --dart-define="API_URL=$ApiUrl"

$source = "build\app\outputs\flutter-apk\app-release.apk"
$destination = Join-Path $PSScriptRoot "KulotMessenger-Internet.apk"
Copy-Item $source $destination -Force
Write-Host "APK created:" -ForegroundColor Green
Write-Host $destination
