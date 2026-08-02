Set-Location $PSScriptRoot
if (Test-Path "messenger.db") {
    Remove-Item "messenger.db" -Force
    Write-Host "Database removed. It will be recreated when the server starts."
} else {
    Write-Host "No database file found."
}
