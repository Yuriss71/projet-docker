#!/bin/bash
# Vérification de l'intégrité du dépôt Restic (intégrité des chunks)

REPO="/backup/repo"
LOG_PREFIX="[VERIFY $(date '+%Y-%m-%d %H:%M:%S')]"

echo "$LOG_PREFIX Vérification de l'intégrité du dépôt..."

if restic check --repo "$REPO"; then
    echo "$LOG_PREFIX Intégrité OK — aucune corruption détectée."
    echo "$(date '+%Y-%m-%d %H:%M:%S') OK" >> /backup/logs/integrity_history.log
else
    echo "$LOG_PREFIX ALERTE : Corruption détectée dans le dépôt !"
    echo "$(date '+%Y-%m-%d %H:%M:%S') FAIL" >> /backup/logs/integrity_history.log
    exit 1
fi

echo "$LOG_PREFIX Statistiques du dépôt :"
restic stats --repo "$REPO"
