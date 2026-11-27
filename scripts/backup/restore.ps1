# Lab 7-8 (Windows / PowerShell): відновлення БД CineVerse з копії.
# Запуск:  powershell -ExecutionPolicy Bypass -File scripts\backup\restore.ps1 -File backups\cineverse_<мітка>.dump
param(
    [Parameter(Mandatory = $true)][string]$File,
    [string]$DbName = "cineverse",
    [string]$DbUser = "cineverse",
    [switch]$Yes
)
$ErrorActionPreference = "Stop"
Set-Location (Join-Path $PSScriptRoot "..\..")
if (-not (Test-Path $File)) { throw "Файл не знайдено: $File" }

Write-Host "[restore] перевірка цілісності"
$shaFile = "$File.sha256"
if (Test-Path $shaFile) {
    $expected = ((Get-Content $shaFile -First 1) -split "\s+")[0].ToLower()
    $actual = (Get-FileHash -Algorithm SHA256 $File).Hash.ToLower()
    if ($expected -ne $actual) { throw "Контрольна сума не збігається - копія пошкоджена" }
    Write-Host "[restore] SHA-256 збігається"
} elseif (-not $Yes) {
    throw "Немає файлу .sha256. Додайте -Yes, щоб продовжити без перевірки"
}

if (-not $Yes) {
    $answer = Read-Host "База '$DbName' буде перезаписана. Продовжити? [y/N]"
    if ($answer -ne "y") { Write-Host "Скасовано"; exit 1 }
}

Write-Host "[restore] зупинка застосунку"
docker compose stop backend

$exists = (docker compose exec -T postgres psql -U $DbUser -d postgres -tAc "SELECT 1 FROM pg_database WHERE datname='$DbName'").Trim()
if ($exists -ne "1") {
    Write-Host "[restore] базу '$DbName' не знайдено - створення"
    docker compose exec -T postgres psql -U $DbUser -d postgres -c "CREATE DATABASE `"$DbName`" OWNER `"$DbUser`""
    if ($LASTEXITCODE -ne 0) { throw "не вдалося створити базу" }
}

$name = Split-Path $File -Leaf
docker compose cp $File "postgres:/tmp/$name"
Write-Host "[restore] pg_restore --clean --if-exists"
docker compose exec -T postgres pg_restore -U $DbUser -d $DbName --clean --if-exists --no-owner --exit-on-error "/tmp/$name"
if ($LASTEXITCODE -ne 0) { throw "pg_restore завершився з помилкою" }
docker compose exec -T postgres rm -f "/tmp/$name" | Out-Null

Write-Host "[restore] запуск застосунку"
docker compose start backend
Write-Host "[restore] OK. Перевірте: http://localhost/api/health/ready"
