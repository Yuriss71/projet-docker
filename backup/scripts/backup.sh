#!/bin/bash
# Script de sauvegarde principal — Restic chiffré
# Cible : fichiers web + dump PostgreSQL

set -euo pipefail

REPO="/backup/repo"
LOG_PREFIX="[BACKUP $(date '+%Y-%m-%d %H:%M:%S')]"
START_TIME=$(date +%s)

echo "$LOG_PREFIX === Début de la sauvegarde ==="

# ─── Sauvegarde des fichiers web ──────────────────────────────────────────────
echo "$LOG_PREFIX Sauvegarde web1 et web2..."

restic backup \
    --repo "$REPO" \
    --tag "web" \
    --tag "web1" \
    /data/web/web1

restic backup \
    --repo "$REPO" \
    --tag "web" \
    --tag "web2" \
    /data/web/web2

echo "$LOG_PREFIX Fichiers web sauvegardés."

# ─── Dump PostgreSQL ──────────────────────────────────────────────────────────
echo "$LOG_PREFIX Dump de la base PostgreSQL..."

DUMP_DIR="/tmp/db_dumps"
mkdir -p "$DUMP_DIR"
DUMP_FILE="$DUMP_DIR/infradb_$(date '+%Y%m%d_%H%M%S').sql.gz"

PGPASSWORD="${POSTGRES_PASSWORD:-Admin2024!}" pg_dump \
    -h db \
    -U "${POSTGRES_USER:-admin}" \
    -d infradb \
    --no-password \
    | gzip > "$DUMP_FILE"

echo "$LOG_PREFIX Dump créé : $DUMP_FILE ($(du -sh "$DUMP_FILE" | cut -f1))"

# Sauvegarde du dump dans Restic
restic backup \
    --repo "$REPO" \
    --tag "database" \
    --tag "postgresql" \
    "$DUMP_FILE"

# Nettoyage dump temporaire
rm -f "$DUMP_FILE"

# ─── Résumé ───────────────────────────────────────────────────────────────────
END_TIME=$(date +%s)
DURATION=$((END_TIME - START_TIME))

echo "$LOG_PREFIX Sauvegarde terminée en ${DURATION}s."
echo "$LOG_PREFIX Snapshots disponibles :"
restic snapshots --repo "$REPO" --last 5

# Point RPO : horodatage de la dernière sauvegarde réussie
echo "$(date '+%Y-%m-%d %H:%M:%S')" > /backup/repo/last_backup_ok

echo "$LOG_PREFIX === Fin de la sauvegarde ==="
