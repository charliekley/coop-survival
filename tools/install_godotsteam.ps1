# Installs the GodotSteam GDExtension into addons\godotsteam\ (git-ignored).
# Usage (PowerShell, from the repo root):  .\tools\install_godotsteam.ps1 C:\Downloads\godotsteam-gdextension.zip
param([Parameter(Mandatory = $true)][string]$Zip)
$ErrorActionPreference = "Stop"
Set-Location (Join-Path $PSScriptRoot "..")
$tmp = Join-Path $env:TEMP ("godotsteam_" + [guid]::NewGuid())
Expand-Archive -Path $Zip -DestinationPath $tmp
$found = Get-ChildItem -Path $tmp -Recurse -Directory | Where-Object { $_.FullName -like "*addons\godotsteam" } | Select-Object -First 1
if (-not $found) { throw "No addons\godotsteam folder in archive" }
if (Test-Path "addons\godotsteam") { Remove-Item -Recurse -Force "addons\godotsteam" }
Copy-Item -Recurse $found.FullName "addons\godotsteam"
Set-Content -Path "steam_appid.txt" -Value "480" -NoNewline
Remove-Item -Recurse -Force $tmp
Write-Host "Installed GodotSteam to addons\godotsteam. Restart the Godot editor."
