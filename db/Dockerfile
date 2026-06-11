FROM postgres:15-alpine
COPY init.sql /docker-entrypoint-initdb.d/01_init.sql
COPY postgresql.conf /etc/postgresql/postgresql.conf
COPY pg_hba.conf /etc/postgresql/pg_hba.conf
ENV POSTGRES_DB=infradb
ENV POSTGRES_USER=admin
ENV POSTGRES_PASSWORD=Admin2024!
RUN mkdir -p /var/lib/postgresql/wal_archive
EXPOSE 5432
