#!/bin/bash
# ════════════════════════════════════════════════════════════════════════════
# Simulateur de pannes — Infrastructure B2
# Usage: ./simulate_failure.sh [scenario]
# Scénarios : web1 | web2 | lb | db | full | chaos
# ════════════════════════════════════════════════════════════════════════════

set -euo pipefail

RED='\033[0;31m'; YELLOW='\033[1;33m'; GREEN='\033[0;32m'
CYAN='\033[0;36m'; BOLD='\033[1m'; RESET='\033[0m'

COMPOSE_FILE="$(dirname "$0")/../docker-compose.yml"
LB_URL="http://localhost:80/health"
SCENARIO="${1:-web1}"
LOG_FILE="/tmp/failure_test_$(date '+%Y%m%d_%H%M%S').log"

log() { echo -e "$1" | tee -a "$LOG_FILE"; }
header() { log "\n${BOLD}${CYAN}╔══════════════════════════════════════╗${RESET}"; log "${BOLD}${CYAN}  $1${RESET}"; log "${BOLD}${CYAN}╚══════════════════════════════════════╝${RESET}"; }
ok() { log "${GREEN}✓ $1${RESET}"; }
warn() { log "${YELLOW}⚠ $1${RESET}"; }
err() { log "${RED}✗ $1${RESET}"; }

# ─── Mesure du RTO ────────────────────────────────────────────────────────────
measure_rto() {
    local service="$1"
    local start_time=$(date +%s%3N)
    local max_wait=60
    local elapsed=0

    log "  Mesure RTO pour $service..."
    while [ $elapsed -lt $max_wait ]; do
        if docker compose -f "$COMPOSE_FILE" ps "$service" 2>/dev/null | grep -q "running\|Up"; then
            local rto=$(( $(date +%s%3N) - start_time ))
            ok "RTO $service : ${rto}ms (${elapsed}s)"
            echo "$rto"
            return 0
        fi
        sleep 1
        elapsed=$((elapsed + 1))
    done
    err "RTO $service : timeout après ${max_wait}s"
    echo "TIMEOUT"
}

# ─── Mesure de disponibilité LB ───────────────────────────────────────────────
check_lb_availability() {
    if curl -sf --max-time 3 "$LB_URL" > /dev/null 2>&1; then
        ok "Load balancer : DISPONIBLE"
        return 0
    else
        err "Load balancer : INDISPONIBLE"
        return 1
    fi
}

# ─── Calcul RPO ───────────────────────────────────────────────────────────────
calculate_rpo() {
    local last_backup_file
    last_backup_file=$(docker exec infra-backup cat /backup/repo/last_backup_ok 2>/dev/null || echo "")
    if [ -n "$last_backup_file" ]; then
        local last_backup
        last_backup=$(date -d "$last_backup_file" +%s 2>/dev/null || date -j -f "%Y-%m-%d %H:%M:%S" "$last_backup_file" +%s 2>/dev/null || echo "0")
        local now=$(date +%s)
        local rpo_seconds=$(( now - last_backup ))
        local rpo_minutes=$(( rpo_seconds / 60 ))
        log "  RPO estimé : ${rpo_minutes} minutes de données potentiellement perdues"
    else
        warn "  RPO : impossible de déterminer (pas de sauvegarde enregistrée)"
    fi
}

# ════════════════════════════════════════════════════════════════════════════
# SCÉNARIOS
# ════════════════════════════════════════════════════════════════════════════

scenario_web_down() {
    local target="$1"
    header "Scénario : Panne du $target"
    log "Timestamp : $(date '+%Y-%m-%d %H:%M:%S')"

    log "\n${BOLD}[1/4] État initial${RESET}"
    check_lb_availability || warn "LB déjà indisponible avant le test"

    log "\n${BOLD}[2/4] Injection de la panne — arrêt de $target${RESET}"
    local fault_start=$(date +%s%3N)
    docker compose -f "$COMPOSE_FILE" stop "$target"
    warn "$target arrêté à $(date '+%H:%M:%S')"

    log "\n${BOLD}[3/4] Test de résilience (le LB doit basculer sur l'autre node)${RESET}"
    sleep 2
    local available=0
    for i in {1..5}; do
        if check_lb_availability; then
            available=1
            ok "Service toujours disponible via le load balancer après $((i*2))s"
            break
        fi
        sleep 2
    done
    [ $available -eq 0 ] && err "Service indisponible malgré le LB !"

    log "\n${BOLD}[4/4] Redémarrage et mesure RTO${RESET}"
    docker compose -f "$COMPOSE_FILE" start "$target"
    rto=$(measure_rto "$target")
    calculate_rpo

    log "\n${BOLD}${GREEN}═══ RÉSULTATS ═══${RESET}"
    log "  Service testé  : $target"
    log "  RTO mesuré     : ${rto}ms"
    log "  Résilience LB  : $([ $available -eq 1 ] && echo 'OUI - service maintenu' || echo 'NON - interruption détectée')"
    log "  Log complet    : $LOG_FILE"
}

scenario_db_down() {
    header "Scénario : Panne Base de Données"
    log "Timestamp : $(date '+%Y-%m-%d %H:%M:%S')"

    log "\n${BOLD}[1/3] Vérification du replica avant panne${RESET}"
    if docker compose -f "$COMPOSE_FILE" ps db-replica 2>/dev/null | grep -q "running\|Up"; then
        ok "Replica PostgreSQL actif — réplication en cours"
    else
        warn "Replica non actif — pas de failover automatique"
    fi

    log "\n${BOLD}[2/3] Arrêt du primaire${RESET}"
    docker compose -f "$COMPOSE_FILE" stop db
    warn "Base primaire arrêtée à $(date '+%H:%M:%S')"
    calculate_rpo

    log "\n${BOLD}[3/3] Redémarrage${RESET}"
    docker compose -f "$COMPOSE_FILE" start db
    rto=$(measure_rto db)

    log "\n${BOLD}${GREEN}═══ RÉSULTATS ═══${RESET}"
    log "  RTO base       : ${rto}ms"
    log "  Log complet    : $LOG_FILE"
}

scenario_full_outage() {
    header "Scénario CHAOS : Panne totale"
    log "${RED}ATTENTION : arrêt de toute l'infrastructure !${RESET}"
    local fault_time=$(date '+%H:%M:%S')

    docker compose -f "$COMPOSE_FILE" stop web1 web2 lb
    warn "web1, web2, lb arrêtés à $fault_time"
    sleep 5

    log "Redémarrage en séquence..."
    docker compose -f "$COMPOSE_FILE" start lb
    docker compose -f "$COMPOSE_FILE" start web1
    docker compose -f "$COMPOSE_FILE" start web2

    local rto_lb; rto_lb=$(measure_rto lb)
    local rto_w1; rto_w1=$(measure_rto web1)
    local rto_w2; rto_w2=$(measure_rto web2)
    calculate_rpo

    log "\n${BOLD}${GREEN}═══ RÉSULTATS ═══${RESET}"
    log "  RTO load balancer : ${rto_lb}ms"
    log "  RTO web1          : ${rto_w1}ms"
    log "  RTO web2          : ${rto_w2}ms"
    log "  Log complet       : $LOG_FILE"
}

# ─── Dispatch ─────────────────────────────────────────────────────────────────
case "$SCENARIO" in
    web1)     scenario_web_down "web1" ;;
    web2)     scenario_web_down "web2" ;;
    db)       scenario_db_down ;;
    chaos|full) scenario_full_outage ;;
    lb)       scenario_web_down "lb" ;;
    *)
        log "Usage: $0 [web1|web2|lb|db|chaos]"
        log ""
        log "Scénarios disponibles:"
        log "  web1   — Arrêt du serveur web 1 (test résilience LB)"
        log "  web2   — Arrêt du serveur web 2 (test résilience LB)"
        log "  lb     — Arrêt du load balancer"
        log "  db     — Arrêt de la base primaire (test failover replica)"
        log "  chaos  — Panne totale (web1 + web2 + lb)"
        exit 1
        ;;
esac
