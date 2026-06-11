FROM alpine:3.19

# Outils : restic, openssh, cron, postgresql-client
RUN apk add --no-cache \
    restic \
    openssh \
    openssh-client \
    dcron \
    postgresql15-client \
    bash \
    curl \
    tzdata

ENV TZ=Europe/Paris

# Répertoires de travail
RUN mkdir -p /backup/repo /backup/scripts /backup/logs /root/.ssh /data/web /data/db

# Clés SSH : on génère une paire dédiée aux sauvegardes
RUN ssh-keygen -t ed25519 -f /root/.ssh/backup_key -N "" -C "backup@infra-b2"

COPY scripts/ /backup/scripts/
RUN chmod +x /backup/scripts/*.sh

# Crontab : backup toutes les heures, vérification journalière
RUN echo "0 * * * * /backup/scripts/backup.sh >> /backup/logs/backup.log 2>&1" > /etc/crontabs/root && \
    echo "30 2 * * * /backup/scripts/verify.sh >> /backup/logs/verify.log 2>&1" >> /etc/crontabs/root && \
    echo "0 3 * * 0 /backup/scripts/prune.sh >> /backup/logs/prune.log 2>&1" >> /etc/crontabs/root

EXPOSE 22

CMD ["/backup/scripts/entrypoint.sh"]
