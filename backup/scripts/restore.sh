#!/bin/bash
# Script de restauration depuis le dépôt Restic
# Usage: ./restore.sh [web1|web2|database] [snapshot_id|latest]

set -euo pipefail

REPO="/backup/repo"
TARGET="${1:-all}"
SNAPSHOT="${2:-latest}"
RESTORE_DIR="/tmp/restore_$(date '+%Y%m%d_%H%M%S')"
LOG_PREFIX="[RESTORE $(date '+%Y-%m-%d %H:%M:%S')]"

echo "$LOG_PREFIX === Début de restauration ==="
echo "$LOG_PREFIX Cible : $TARGET | Snapshot : $SNAPSHOT"

mkdir -p "$RESTORE_DIR"

case "$TARGET" in
    web1|web2)
        echo "$LOG_PREFIX Restauration des fichiers $TARGET..."
        restic restore "$SNAPSHOT" \
            --repo "$REPO" \
            --tag "$TARGET" \
            --target "$RESTORE_DIR"
        echo "$LOG_PREFIX Fichiers restaurés dans : $RESTORE_DIR"
        ;;

    database)
        echo "$LOG_PREFIX Restauration du dump PostgreSQL..."
        restic restore "$SNAPSHOT" \
            --repo "$REPO" \
            --tag "database" \
            --target "$RESTORE_DIR"

        DUMP_FILE=$(find "$RESTORE_DIR" -name "*.sql.gz" | sort | tail -1)
        if [ -z "$DUMP_FILE" ]; then
            echo "$LOG_PREFIX ERREUR : Aucun dump trouvé dans le snapshot."
            exit 1
        fi

        echo "$LOG_PREFIX Dump trouvé : $DUMP_FILE"
        echo "$LOG_PREFIX Restauration dans PostgreSQL..."

        PGPASSWORD="${POSTGRES_PASSWORD:-Admin2024!}" psql \
            -h db \
            -U "${POSTGRES_USER:-admin}" \
            -d postgres \
            -c "DROP DATABASE IF EXISTS infradb_restore;"

        PGPASSWORD="${POSTGRES_PASSWORD:-Admin2024!}" psql \
            -h db \
            -U "${POSTGRES_USER:-admin}" \
            -d postgres \
            -c "CREATE DATABASE infradb_restore;"

        zcat "$DUMP_FILE" | PGPASSWORD="${POSTGRES_PASSWORD:-Admin2024!}" psql \
            -h db \
            -U "${POSTGRES_USER:-admin}" \
            -d infradb_restore

        echo "$LOG_PREFIX Base restaurée dans infradb_restore"
        echo "$LOG_PREFIX Pour promouvoir : renommez infradb_restore → infradb"
        ;;

    all)
        echo "$LOG_PREFIX Restauration complète..."
        "$0" web1 "$SNAPSHOT"
        "$0" web2 "$SNAPSHOT"
        "$0" database "$SNAPSHOT"
        ;;

    *)
        echo "Usage: $0 [web1|web2|database|all] [snapshot_id|latest]"
        exit 1
        ;;
esac

echo "$LOG_PREFIX === Restauration terminée ==="
echo "$LOG_PREFIX Fichiers disponibles dans : $RESTORE_DIR"
