#!/bin/bash
# Politique de rétention des sauvegardes
# Stratégie : 24 dernières heures, 7 jours, 4 semaines, 12 mois

REPO="/backup/repo"
LOG_PREFIX="[PRUNE $(date '+%Y-%m-%d %H:%M:%S')]"

echo "$LOG_PREFIX Application de la politique de rétention..."
echo "$LOG_PREFIX Politique : 24h/7j/4semaines/12mois"

restic forget \
    --repo "$REPO" \
    --keep-last 24 \
    --keep-daily 7 \
    --keep-weekly 4 \
    --keep-monthly 12 \
    --prune \
    --group-by tags

echo "$LOG_PREFIX Purge terminée."
echo "$LOG_PREFIX Snapshots restants :"
restic snapshots --repo "$REPO"
