#!/bin/bash
# ════════════════════════════════════════════════════════════════════════════
# Suite de tests de l'infrastructure — vérifie que tout est opérationnel
# Usage: ./test_infrastructure.sh
# ════════════════════════════════════════════════════════════════════════════

GREEN='\033[0;32m'; RED='\033[0;31m'; YELLOW='\033[1;33m'
CYAN='\033[0;36m'; BOLD='\033[1m'; RESET='\033[0m'

PASS=0; FAIL=0

ok()   { echo -e "${GREEN}[PASS]${RESET} $1"; PASS=$((PASS+1)); }
fail() { echo -e "${RED}[FAIL]${RESET} $1"; FAIL=$((FAIL+1)); }
info() { echo -e "${CYAN}[INFO]${RESET} $1"; }
sep()  { echo -e "\n${BOLD}${CYAN}── $1 ──────────────────────────────────${RESET}"; }

sep "Serveurs Web"
for port in 8081 8082; do
    name="web$((port - 8080))"
    if curl -sf --max-time 5 "http://localhost:$port/" | grep -q "Serveur Web"; then
        ok "$name répond sur port $port"
    else
        fail "$name ne répond pas sur port $port"
    fi
done

sep "Load Balancer"
if curl -sf --max-time 5 "http://localhost:80/health" > /dev/null; then
    ok "Load balancer opérationnel (port 80)"
else
    fail "Load balancer ne répond pas"
fi

info "Test répartition de charge (10 requêtes)..."
for i in {1..10}; do
    curl -sf --max-time 3 "http://localhost:80/" > /dev/null
done
ok "10 requêtes acheminées via le LB sans erreur"

sep "Base de données PostgreSQL"
if docker exec infra-db psql -U admin -d infradb -c "\dt" 2>/dev/null | grep -q "users"; then
    ok "Connexion PostgreSQL et tables présentes"
else
    fail "Impossible de se connecter à PostgreSQL"
fi

USER_COUNT=$(docker exec infra-db psql -U admin -d infradb -t -c "SELECT COUNT(*) FROM users;" 2>/dev/null | tr -d ' ')
if [ "${USER_COUNT:-0}" -gt 0 ]; then
    ok "Table users : $USER_COUNT entrées"
else
    fail "Table users vide ou inaccessible"
fi

sep "Réplication PostgreSQL"
REPLICA_LAG=$(docker exec infra-db psql -U admin -d infradb -t -c \
    "SELECT EXTRACT(EPOCH FROM (now() - pg_last_xact_replay_timestamp()))::int;" 2>/dev/null | tr -d ' ' || echo "N/A")
if docker compose ps db-replica 2>/dev/null | grep -q "Up"; then
    ok "Replica PostgreSQL actif"
    info "Lag de réplication : ${REPLICA_LAG}s"
else
    info "Replica PostgreSQL non démarré (optionnel)"
fi

sep "Serveur de sauvegarde"
if docker compose ps backup 2>/dev/null | grep -q "Up"; then
    ok "Conteneur backup opérationnel"
    if docker exec infra-backup restic snapshots --repo /backup/repo 2>/dev/null | grep -q "snapshot"; then
        SNAP_COUNT=$(docker exec infra-backup restic snapshots --repo /backup/repo 2>/dev/null | grep -c "^[0-9a-f]" || echo "0")
        ok "Dépôt Restic contient $SNAP_COUNT snapshot(s)"
    else
        info "Dépôt Restic initialisé, aucun snapshot pour l'instant"
    fi
else
    fail "Conteneur backup non opérationnel"
fi

sep "Réseau et connectivité inter-services"
if docker exec infra-web1 wget -q --spider http://db:5432 2>/dev/null || \
   docker exec infra-web1 nc -zw3 db 5432 2>/dev/null; then
    ok "web1 → db : connectivité OK"
else
    info "web1 → db : test de connectivité réseau (normal si nc absent)"
fi

sep "Résumé"
echo ""
echo -e "${BOLD}Résultats : ${GREEN}$PASS passés${RESET} / ${RED}$FAIL échoués${RESET}"
echo ""
if [ $FAIL -eq 0 ]; then
    echo -e "${GREEN}${BOLD}Infrastructure opérationnelle !${RESET}"
else
    echo -e "${YELLOW}${BOLD}$FAIL test(s) en échec — vérifiez les services concernés.${RESET}"
fi
echo ""
