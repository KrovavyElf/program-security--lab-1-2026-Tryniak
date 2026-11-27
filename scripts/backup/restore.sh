#!/usr/bin/env bash
# Lab 7-8: відновлення БД CineVerse з резервної копії.
# Використання:  ./scripts/backup/restore.sh backups/cineverse_<мітка>.dump [--yes]
# Працює і тоді, коли базу повністю видалено (DROP DATABASE): тоді її буде створено заново.
# Змінні: DB_NAME, DB_USER, DB_EXEC (див. backup.sh), APP_STOP="docker compose stop backend", APP_START="docker compose start backend"
set -euo pipefail
cd "$(dirname "$0")/../.."

FILE="${1:-}"
ASSUME_YES="${2:-}"
[ -n "$FILE" ] && [ -f "$FILE" ] || { echo "Використання: $0 <файл.dump> [--yes]"; exit 2; }

DB_NAME="${DB_NAME:-cineverse}"
DB_USER="${DB_USER:-cineverse}"
DB_EXEC="${DB_EXEC:-docker compose exec -T postgres}"
APP_STOP="${APP_STOP:-docker compose stop backend}"
APP_START="${APP_START:-docker compose start backend}"

echo "[restore] перевірка цілісності: $FILE"
if [ -f "$FILE.sha256" ]; then
  ( cd "$(dirname "$FILE")" && sha256sum -c "$(basename "$FILE").sha256" )
else
  echo "[restore] УВАГА: немає файлу .sha256 — цілісність не підтверджено"
  [ "$ASSUME_YES" = "--yes" ] || { echo "Перервано (додайте --yes, щоб продовжити без контрольної суми)"; exit 3; }
fi

if [ "$ASSUME_YES" != "--yes" ]; then
  read -r -p "База '$DB_NAME' буде перезаписана даними з копії. Продовжити? [y/N] " ANSWER
  [ "$ANSWER" = "y" ] || { echo "Скасовано"; exit 1; }
fi

echo "[restore] зупинка застосунку"
$APP_STOP || true

# shellcheck disable=SC2086
EXISTS="$($DB_EXEC psql -U "$DB_USER" -d postgres -tAc "SELECT 1 FROM pg_database WHERE datname='${DB_NAME}'" | tr -d '[:space:]')"
if [ "$EXISTS" != "1" ]; then
  echo "[restore] базу '$DB_NAME' не знайдено — створення"
  # shellcheck disable=SC2086
  $DB_EXEC psql -U "$DB_USER" -d postgres -c "CREATE DATABASE \"${DB_NAME}\" OWNER \"${DB_USER}\""
fi

echo "[restore] pg_restore --clean --if-exists"
# shellcheck disable=SC2086
$DB_EXEC pg_restore -U "$DB_USER" -d "$DB_NAME" --clean --if-exists --no-owner --exit-on-error < "$FILE"

echo "[restore] запуск застосунку"
$APP_START || true
echo "[restore] OK. Перевірте: curl http://localhost/api/health/ready"
