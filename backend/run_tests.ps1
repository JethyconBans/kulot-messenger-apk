$ErrorActionPreference = "Stop"
Set-Location $PSScriptRoot
if (-not (Test-Path ".venv")) { py -3.12 -m venv .venv }
& .\.venv\Scripts\python.exe -m pip install -r requirements.txt
$env:PYTHONPATH = $PSScriptRoot
& .\.venv\Scripts\python.exe -m unittest discover -s tests -v
