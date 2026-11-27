# Lab 7-8 (Windows / PowerShell): резервна копія PostgreSQL CineVerse + SHA-256 + перевірка + ротація.
# Запуск з кореня репозиторію:  powershell -ExecutionPolicy Bypass -File scripts\backup\backup.ps1
param(
    [string]$BackupDir = "backups",
    [int]$RetentionDays = 14,
    [string]$DbName = "cineverse",
    [string]$DbUser = "cineverse"
)
$ErrorActionPreference = "Stop"
Set-Location (Join-Path $PSScriptRoot "..\..")

$stamp = (Get-Date).ToUniversalTime().ToString("yyyyMMddTHHmmssZ")
$name  = "cineverse_$stamp.dump"
New-Item -ItemType Directory -Force -Path $BackupDir | Out-Null
$target = Join-Path $BackupDir $name

Write-Host "[backup] створення копії всередині контейнера"
# Дамп робимо всередині контейнера й копіюємо файл: PowerShell 5.1 псує бінарний вивід при перенаправленні.
docker compose exec -T postgres pg_dump -U $DbUser -d $DbName -Fc --no-owner -f "/tmp/$name"
if ($LASTEXITCODE -ne 0) { throw "pg_dump завершився з помилкою" }
docker compose cp "postgres:/tmp/$name" $target
if ($LASTEXITCODE -ne 0) { throw "не вдалося скопіювати дамп з контейнера" }

Write-Host "[backup] перевірка: pg_restore --list"
docker compose exec -T postgres pg_restore --list "/tmp/$name" | Out-Null
if ($LASTEXITCODE -ne 0) { throw "архів пошкоджений" }
docker compose exec -T postgres rm -f "/tmp/$name" | Out-Null

Write-Host "[backup] контрольна сума SHA-256"
$hash = (Get-FileHash -Algorithm SHA256 $target).Hash.ToLower()
"$hash  $name" | Set-Content -Encoding ascii "$target.sha256"

Write-Host "[backup] ротація: видалення копій старших за $RetentionDays дн."
Get-ChildItem $BackupDir -Filter "cineverse_*.dump*" |
    Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-$RetentionDays) } |
    Remove-Item -Force -Verbose

Write-Host "[backup] OK: $target ($((Get-Item $target).Length) байт)"
