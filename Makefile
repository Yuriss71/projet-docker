# ════════════════════════════════════════════════════════════════════════════
# Infrastructure B2 — Makefile
# ════════════════════════════════════════════════════════════════════════════

.PHONY: all up down restart build logs status test backup restore \
        simulate-web1 simulate-web2 simulate-db simulate-chaos \
        setup-replicator clean help

COMPOSE = docker compose
SCRIPTS = ./scripts

# ── Démarrage ─────────────────────────────────────────────────────────────────
up:
	@echo "Démarrage de l'infrastructure..."
	$(COMPOSE) up -d --build
	@echo "Attente de la stabilisation des services..."
	@sleep 5
	@$(MAKE) status

up-no-replica:
	$(COMPOSE) up -d --build lb web1 web2 db backup

# ── Arrêt ─────────────────────────────────────────────────────────────────────
down:
	$(COMPOSE) down

clean:
	$(COMPOSE) down -v --remove-orphans
	docker system prune -f

# ── Build ─────────────────────────────────────────────────────────────────────
build:
	$(COMPOSE) build --no-cache

# ── Monitoring ────────────────────────────────────────────────────────────────
status:
	@echo "\n=== État des conteneurs ==="
	$(COMPOSE) ps
	@echo "\n=== Santé des services ==="
	@docker inspect --format='{{.Name}} → {{.State.Health.Status}}' \
		infra-lb infra-web1 infra-web2 infra-db 2>/dev/null || true

logs:
	$(COMPOSE) logs -f --tail=50

logs-lb:
	$(COMPOSE) logs -f --tail=50 lb

logs-db:
	$(COMPOSE) logs -f --tail=50 db

logs-backup:
	$(COMPOSE) logs -f --tail=50 backup

# ── Tests ─────────────────────────────────────────────────────────────────────
test:
	@chmod +x $(SCRIPTS)/test_infrastructure.sh
	$(SCRIPTS)/test_infrastructure.sh

# ── Simulations de panne ──────────────────────────────────────────────────────
simulate-web1:
	@chmod +x $(SCRIPTS)/simulate_failure.sh
	$(SCRIPTS)/simulate_failure.sh web1

simulate-web2:
	@chmod +x $(SCRIPTS)/simulate_failure.sh
	$(SCRIPTS)/simulate_failure.sh web2

simulate-db:
	@chmod +x $(SCRIPTS)/simulate_failure.sh
	$(SCRIPTS)/simulate_failure.sh db

simulate-chaos:
	@chmod +x $(SCRIPTS)/simulate_failure.sh
	$(SCRIPTS)/simulate_failure.sh chaos

# ── Sauvegarde ────────────────────────────────────────────────────────────────
backup:
	docker exec infra-backup /backup/scripts/backup.sh

backup-verify:
	docker exec infra-backup /backup/scripts/verify.sh

backup-list:
	docker exec infra-backup restic snapshots --repo /backup/repo

backup-prune:
	docker exec infra-backup /backup/scripts/prune.sh

# ── Restauration ──────────────────────────────────────────────────────────────
restore-web1:
	docker exec infra-backup /backup/scripts/restore.sh web1 latest

restore-web2:
	docker exec infra-backup /backup/scripts/restore.sh web2 latest

restore-db:
	docker exec infra-backup /backup/scripts/restore.sh database latest

# ── Base de données ───────────────────────────────────────────────────────────
db-shell:
	docker exec -it infra-db psql -U admin -d infradb

db-replica-status:
	docker exec infra-db psql -U admin -d infradb -c \
		"SELECT client_addr, state, sent_lsn, write_lsn, flush_lsn, replay_lsn, sync_state FROM pg_stat_replication;"

db-setup-replicator:
	docker exec infra-db psql -U admin -d infradb -c \
		"CREATE ROLE replicator WITH REPLICATION LOGIN PASSWORD 'replicator_pass';" || true

# ── Aide ──────────────────────────────────────────────────────────────────────
help:
	@echo ""
	@echo "Infrastructure B2 — Commandes disponibles"
	@echo ""
	@echo "  make up              Démarrer toute l'infrastructure"
	@echo "  make up-no-replica   Démarrer sans le replica PostgreSQL"
	@echo "  make down            Arrêter l'infrastructure"
	@echo "  make clean           Arrêter + supprimer les volumes"
	@echo "  make build           Rebuild les images"
	@echo "  make status          État des conteneurs"
	@echo "  make logs            Logs en temps réel"
	@echo "  make test            Suite de tests complète"
	@echo ""
	@echo "  make simulate-web1   Simuler panne web1"
	@echo "  make simulate-web2   Simuler panne web2"
	@echo "  make simulate-db     Simuler panne base de données"
	@echo "  make simulate-chaos  Panne totale (web1+web2+lb)"
	@echo ""
	@echo "  make backup          Déclencher une sauvegarde manuelle"
	@echo "  make backup-verify   Vérifier l'intégrité du dépôt"
	@echo "  make backup-list     Lister les snapshots"
	@echo "  make restore-db      Restaurer la base depuis la dernière sauvegarde"
	@echo ""
	@echo "  make db-shell        Shell PostgreSQL interactif"
	@echo "  make db-replica-status  État de la réplication"
	@echo ""
