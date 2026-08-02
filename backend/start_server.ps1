$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot

if (-not (Test-Path ".venv")) {
    py -3.12 -m venv .venv
}

& .\.venv\Scripts\python.exe -m pip install --upgrade pip
& .\.venv\Scripts\python.exe -m pip install -r requirements.txt

$env:FLASK_DEBUG = "1"
$env:SOCKETIO_ASYNC_MODE = "threading"

Write-Host ""
Write-Host "Local test server addresses:" -ForegroundColor Cyan
$ips = Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
    Where-Object { $_.IPAddress -notlike "127.*" -and $_.IPAddress -notlike "169.254*" } |
    Select-Object -ExpandProperty IPAddress
foreach ($ip in $ips) { Write-Host "  http://${ip}:5000" }
Write-Host ""

& .\.venv\Scripts\python.exe app.py
