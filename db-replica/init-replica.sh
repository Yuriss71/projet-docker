#!/bin/bash
# Script d'initialisation du replica PostgreSQL en streaming replication

set -e

echo "[REPLICA] Attente que le primaire soit prêt..."
until pg_isready -h db -p 5432 -U admin; do
    sleep 2
done

echo "[REPLICA] Nettoyage du datadir..."
rm -rf /var/lib/postgresql/data/*

echo "[REPLICA] Clonage base depuis le primaire (pg_basebackup)..."
PGPASSWORD=replicator_pass pg_basebackup \
    -h db \
    -U replicator \
    -D /var/lib/postgresql/data \
    -P \
    --wal-method=stream \
    -R

echo "[REPLICA] Configuration standby..."
cat >> /var/lib/postgresql/data/postgresql.auto.conf <<EOF
primary_conninfo = 'host=db port=5432 user=replicator password=replicator_pass application_name=replica1'
EOF

touch /var/lib/postgresql/data/standby.signal

echo "[REPLICA] Initialisation terminée, démarrage PostgreSQL..."
exec postgres -D /var/lib/postgresql/data
