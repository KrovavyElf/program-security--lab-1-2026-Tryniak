#!/usr/bin/env bash
# Lab 7-8: резервна копія PostgreSQL CineVerse + контрольна сума + перевірка читабельності + ротація.
# Використання:  ./scripts/backup/backup.sh            (з кореня репозиторію, docker compose запущено)
# Змінні (необов'язкові): BACKUP_DIR=backups  RETENTION_DAYS=14  DB_NAME=cineverse  DB_USER=cineverse
#                         DB_EXEC="docker compose exec -T postgres"  (як виконувати pg_dump/pg_restore)
set -euo pipefail
cd "$(dirname "$0")/../.."

BACKUP_DIR="${BACKUP_DIR:-backups}"
RETENTION_DAYS="${RETENTION_DAYS:-14}"
DB_NAME="${DB_NAME:-cineverse}"
DB_USER="${DB_USER:-cineverse}"
DB_EXEC="${DB_EXEC:-docker compose exec -T postgres}"

STAMP="$(date -u +%Y%m%dT%H%M%SZ)"
FILE="$BACKUP_DIR/cineverse_${STAMP}.dump"
mkdir -p "$BACKUP_DIR"

echo "[backup] створення копії: $FILE"
# Формат custom (-Fc): стиснений, дозволяє вибіркове відновлення через pg_restore.
# Пишемо у тимчасовий файл, щоб обірваний дамп ніколи не виглядав як готова копія.
# shellcheck disable=SC2086
$DB_EXEC pg_dump -U "$DB_USER" -d "$DB_NAME" -Fc --no-owner > "$FILE.tmp"
mv "$FILE.tmp" "$FILE"

echo "[backup] контрольна сума SHA-256"
( cd "$BACKUP_DIR" && sha256sum "$(basename "$FILE")" > "$(basename "$FILE").sha256" )

echo "[backup] перевірка: архів читається pg_restore"
# shellcheck disable=SC2086
$DB_EXEC pg_restore --list < "$FILE" > /dev/null

echo "[backup] ротація: видалення копій старших за ${RETENTION_DAYS} дн."
find "$BACKUP_DIR" -maxdepth 1 -name 'cineverse_*.dump*' -type f -mtime "+${RETENTION_DAYS}" -print -delete

SIZE="$(wc -c < "$FILE" | tr -d ' ')"
echo "[backup] OK: $FILE (${SIZE} байт)"
