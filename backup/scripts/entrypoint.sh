#!/bin/bash
set -e

echo "[BACKUP] Démarrage du serveur de sauvegarde..."

# Initialiser le dépôt Restic si inexistant
if [ ! -f /backup/repo/config ]; then
    echo "[BACKUP] Initialisation du dépôt Restic chiffré..."
    restic init --repo /backup/repo
    echo "[BACKUP] Dépôt initialisé avec succès."
fi

# Générer la clé publique SSH (accessible via volume pour les autres conteneurs)
if [ -f /root/.ssh/backup_key.pub ]; then
    cp /root/.ssh/backup_key.pub /backup/repo/backup_key.pub
    echo "[BACKUP] Clé publique SSH exportée."
fi

# Lancer le daemon SSH (pour réception des sauvegardes distantes)
mkdir -p /run/sshd
/usr/sbin/sshd -D &

echo "[BACKUP] Démarrage du cron daemon..."
crond -f -l 6 &

echo "[BACKUP] Serveur de sauvegarde opérationnel."
echo "[BACKUP] Stratégie : sauvegarde toutes les heures, vérification quotidienne à 2h30, purge hebdomadaire."

# Keepalive
wait
