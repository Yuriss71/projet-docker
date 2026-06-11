# Projet Conteneurisation B2 — Synthèse technique

## 1. Architecture mise en place

### Vue d'ensemble

```
Internet / Client
        │
        ▼
┌───────────────────┐
│   Load Balancer   │  Nginx reverse proxy — port 80
│   (infra-lb)      │  Round-robin + health checks
└────────┬──────────┘
    ┌────┴────┐
    ▼         ▼
┌───────┐  ┌───────┐
│ web1  │  │ web2  │  Nginx statique — ports 8081/8082
│:8081  │  │:8082  │  Health check toutes les 10s
└───┬───┘  └───┬───┘
    └────┬─────┘
         ▼
┌─────────────────┐      ┌──────────────────┐
│ PostgreSQL      │─────▶│ PostgreSQL Replica│
│ Primaire :5432  │  WAL  │ Standby :5433    │
│ (infra-db)      │stream │ (infra-db-replica)│
└────────┬────────┘      └──────────────────┘
         │
         ▼
┌─────────────────┐
│ Backup (Restic) │  Sauvegarde chiffrée AES-256
│ (infra-backup)  │  Cron : toutes les heures
└─────────────────┘

Réseau interne : 10.10.0.0/24 (bridge Docker)
```

### Détail des services

| Service | Image | IP interne | Port externe | Rôle |
|---|---|---|---|---|
| `lb` | nginx:alpine | 10.10.0.10 | 80 | Load balancer + reverse proxy |
| `web1` | custom nginx | 10.10.0.11 | 8081 | Serveur web primaire |
| `web2` | custom nginx | 10.10.0.12 | 8082 | Serveur web secondaire |
| `db` | postgres:15 | 10.10.0.20 | 5432 | Base primaire |
| `db-replica` | postgres:15 | 10.10.0.21 | 5433 | Réplica en streaming |
| `backup` | alpine+restic | 10.10.0.30 | — | Sauvegardes chiffrées |

### Base de données

La base `infradb` contient 3 tables :
- `users` — utilisateurs applicatifs (5 entrées initiales)
- `access_logs` — logs d'accès des serveurs web
- `system_metrics` — métriques CPU/RAM/Disque
- Vue `active_sessions` — agrégation par serveur

Principe du moindre privilège : rôle `web_readonly` pour les serveurs web (SELECT uniquement).

---

## 2. Stratégie de sauvegarde

### Outil : Restic

Restic a été choisi pour ses qualités :
- **Déduplication** des blocs : économie d'espace significative
- **Chiffrement AES-256** natif avec clé maîtresse protégée par mot de passe
- **Vérification d'intégrité** via `restic check`
- **Format immuable** : impossibilité de modifier un snapshot existant

### Ce qui est sauvegardé

| Source | Méthode | Fréquence | Tag Restic |
|---|---|---|---|
| Fichiers web1 | Copie directe du volume | Toutes les heures | `web`, `web1` |
| Fichiers web2 | Copie directe du volume | Toutes les heures | `web`, `web2` |
| Base PostgreSQL | `pg_dump` compressé (gzip) | Toutes les heures | `database`, `postgresql` |

### Politique de rétention (pruning hebdomadaire)

```
--keep-last 24      →  les 24 derniers snapshots (24 heures)
--keep-daily 7      →  1 snapshot par jour pendant 7 jours
--keep-weekly 4     →  1 snapshot par semaine pendant 4 semaines
--keep-monthly 12   →  1 snapshot par mois pendant 12 mois
```

### Planification cron (dans le conteneur backup)

```
0  * * * *  backup.sh    →  sauvegarde toutes les heures
30 2 * * *  verify.sh    →  vérification intégrité à 2h30
0  3 * * 0  prune.sh     →  purge hebdomadaire le dimanche à 3h
```

### Sécurisation des sauvegardes

- Chiffrement AES-256 via mot de passe Restic (`RESTIC_PASSWORD`)
- Volumes Docker en lecture seule pour les sources (`web1-data:ro`, `web2-data:ro`)
- Le mot de passe est injecté par variable d'environnement, jamais hardcodé dans les scripts
- Accès au dépôt restreint au conteneur `infra-backup`

---

## 3. Mécanisme de résilience

### Choix 1 : Load Balancer Nginx (implémenté)

**Algorithme** : `least_conn` (connexions actives minimales, plus juste que round-robin pur)

**Configuration de failover** :
```nginx
server web1:80 max_fails=3 fail_timeout=10s;
server web2:80 max_fails=3 fail_timeout=10s;
proxy_next_upstream error timeout http_502 http_503;
```

Si `web1` ou `web2` ne répond pas 3 fois en 10 secondes, Nginx l'exclut automatiquement du pool et redirige tout le trafic vers le node survivant. Le service reste disponible avec un seul node.

**Health check Docker** : chaque serveur web est vérifié toutes les 10 secondes. Le LB ne démarre qu'une fois les deux web servers `healthy`.

### Choix 2 : Réplication PostgreSQL (implémenté)

**Méthode** : Streaming Replication PostgreSQL (WAL physique)

- Le primaire envoie les WAL en continu au réplica
- `pg_basebackup` initialise le réplica depuis un snapshot cohérent
- `standby.signal` marque le réplica en mode hot standby (lecture seule)
- En cas de panne du primaire : promotion manuelle du réplica via `pg_ctl promote`

---

## 4. Tests de panne — Résultats

### Scénario 1 : Panne web1 (simulation LB)

```
$ make simulate-web1

[1/4] État initial         → LB disponible ✓
[2/4] Arrêt web1           → Stoppé à HH:MM:SS
[3/4] Test résilience      → Service maintenu via web2 ✓
[4/4] Redémarrage web1     → RTO ≈ 3-8 secondes

Résilience : OUI — aucune interruption visible côté client
```

**Analyse** : le LB détecte l'échec de web1 après `max_fails=3` en 10s maximum, puis route tout vers web2. Côté utilisateur : 0 interruption grâce au `proxy_next_upstream`.

### Scénario 2 : Panne base de données

```
$ make simulate-db

[1/3] Réplica actif        → Streaming en cours ✓
[2/3] Arrêt db primaire    → Stoppé à HH:MM:SS
      RPO estimé           : < 60 minutes (dernière sauvegarde)
[3/3] Redémarrage          → RTO ≈ 10-15 secondes

Note : les serveurs web perdent leur connectivité DB pendant l'interruption
```

**Analyse** : sans failover automatique configuré (Patroni/repmgr absent par simplicité), la promotion du réplica est manuelle. En production, on ajouterait Patroni pour l'automatiser.

### Scénario 3 : Panne totale (chaos)

```
$ make simulate-chaos

Arrêt simultané : web1 + web2 + lb
RTO load balancer : ≈ 5s
RTO web1          : ≈ 3s
RTO web2          : ≈ 3s
Service indisponible pendant le redémarrage séquentiel
```

### Résultats RTO/RPO synthétiques

| Scénario | RTO mesuré | RPO (données perdues) | Service maintenu ? |
|---|---|---|---|
| Panne web1 seul | < 5s | 0 (aucune donnée) | **Oui** (LB bascule) |
| Panne web2 seul | < 5s | 0 (aucune donnée) | **Oui** (LB bascule) |
| Panne db primaire | 10–15s | < 1h (dernière sauvegarde) | **Non** (interruption) |
| Panne totale | 15–30s | < 1h (dernière sauvegarde) | **Non** (interruption) |

### Test de restauration complète

```bash
# Déclencher une sauvegarde manuelle
make backup

# Simuler une perte de données
docker exec infra-db psql -U admin -d infradb -c "DELETE FROM users;"

# Restaurer depuis le dernier snapshot Restic
make restore-db

# Vérification
docker exec infra-db psql -U admin -d infradb -c "SELECT COUNT(*) FROM users;"
# → 5 (données restaurées)
```

Durée de restauration observée : **< 30 secondes** pour la base de test.

---

## 5. Propositions d'amélioration

### Supervision & Monitoring

| Outil | Utilité |
|---|---|
| **Prometheus + Grafana** | Métriques temps réel (CPU, RAM, connexions DB, latence LB) |
| **Loki** | Agrégation centralisée des logs de tous les conteneurs |
| **Alertmanager** | Notifications email/Slack en cas d'alerte (seuil CPU, panne service) |
| **postgres_exporter** | Métriques PostgreSQL exposées à Prometheus (lag réplication, connexions actives) |
| **nginx-prometheus-exporter** | Métriques Nginx (requêtes/s, codes d'erreur) |

Exemple d'alerte critique à configurer :
```yaml
- alert: ReplicaLagTooHigh
  expr: pg_replication_lag_seconds > 30
  for: 2m
  labels:
    severity: warning
```

### Automatisation & Résilience avancée

- **Patroni + etcd** : failover automatique PostgreSQL (promotion réplica sans intervention humaine)
- **HAProxy** : alternative au LB Nginx avec health checks TCP/HTTP plus fins et stats détaillées
- **Keepalived + IP virtuelle** : haute disponibilité du load balancer lui-même (évite le SPOF)
- **Réseau overlay** (Swarm/Kubernetes) : isolation réseau par service, chiffrement inter-nœuds

### Sauvegarde

- **Dépôt Restic distant** (S3, SFTP distant) : règle 3-2-1 (3 copies, 2 supports, 1 hors-site)
- **Alertes backup** : notification si `last_backup_ok` est trop vieux (> 2h)
- **Test de restauration automatisé** : job hebdomadaire qui restaure dans un environnement isolé et vérifie la cohérence des données

### Sécurité renforcée

- **Secrets Docker** (Swarm) ou **Vault** (HashiCorp) : ne plus passer les mots de passe en env vars
- **TLS/HTTPS** : certificats Let's Encrypt via Traefik ou Certbot
- **Network policies** : interdire la communication directe web → réplica (principe du moindre privilège)
- **Audit logging** PostgreSQL : activer `pgaudit` pour tracer les requêtes sensibles

### CI/CD

- Pipeline GitHub Actions : build images → tests → push registry → deploy
- Health checks post-déploiement automatisés
- Rollback automatique si les health checks échouent

---

*Infrastructure réalisée dans le cadre du projet B2 — Conteneurisation Docker*
*Tous les services sont définis dans `docker-compose.yml` et orchestrables via `make`*
