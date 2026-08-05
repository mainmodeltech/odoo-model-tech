#!/usr/bin/env bash
# backup.sh — Sauvegarde PostgreSQL + filestore Odoo (déploiement Dokploy).
#
# Sous Dokploy, les conteneurs portent des noms générés (ex : compta-prod-odoo-1).
# Repère-les avec :  docker ps --format '{{.Names}}' | grep odoo
# Puis exporte les variables avant de lancer le script :
#
#   export DB_CONTAINER=compta-prod-db-1
#   export ODOO_CONTAINER=compta-prod-odoo-1
#   ./scripts/backup.sh compta
#
set -euo pipefail

DB_NAME="${1:-compta}"
DB_CONTAINER="${DB_CONTAINER:?Définis DB_CONTAINER (docker ps | grep db)}"
ODOO_CONTAINER="${ODOO_CONTAINER:?Définis ODOO_CONTAINER (docker ps | grep odoo)}"
DB_USER="${DB_USER:-odoo}"
BACKUP_DIR="${BACKUP_DIR:-./backups}"
DATE=$(date +%Y%m%d_%H%M%S)

mkdir -p "$BACKUP_DIR"

echo ">> Dump PostgreSQL ($DB_NAME) depuis $DB_CONTAINER..."
docker exec "$DB_CONTAINER" pg_dump -U "$DB_USER" -Fc "$DB_NAME" \
  > "$BACKUP_DIR/${DB_NAME}_${DATE}.dump"

echo ">> Archive du filestore depuis $ODOO_CONTAINER..."
docker run --rm \
  --volumes-from "$ODOO_CONTAINER" \
  -v "$(pwd)/$BACKUP_DIR":/backup \
  alpine tar czf "/backup/filestore_${DB_NAME}_${DATE}.tar.gz" \
  -C /var/lib/odoo/filestore "$DB_NAME" 2>/dev/null || echo "   (filestore vide/absent, ignoré)"

echo ">> Rotation : conservation 14 jours..."
find "$BACKUP_DIR" -type f -mtime +14 -delete
echo ">> Terminé : $BACKUP_DIR"
