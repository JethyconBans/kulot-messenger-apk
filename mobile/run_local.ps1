param(
    [string]$ApiUrl = "http://10.0.2.2:5000"
)

$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot
& .\setup_flutter.ps1
flutter run --dart-define="API_URL=$ApiUrl"
