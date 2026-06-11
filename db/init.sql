-- Base de données principale de l'infrastructure B2
CREATE DATABASE infradb;
\c infradb;

-- Table des utilisateurs applicatifs
CREATE TABLE users (
    id          SERIAL PRIMARY KEY,
    username    VARCHAR(50) UNIQUE NOT NULL,
    email       VARCHAR(100) UNIQUE NOT NULL,
    role        VARCHAR(20) NOT NULL DEFAULT 'user',
    created_at  TIMESTAMP DEFAULT NOW()
);

-- Table des logs d'accès web
CREATE TABLE access_logs (
    id          SERIAL PRIMARY KEY,
    server_id   VARCHAR(10) NOT NULL,
    client_ip   INET,
    method      VARCHAR(10),
    path        VARCHAR(255),
    status_code INT,
    response_ms INT,
    logged_at   TIMESTAMP DEFAULT NOW()
);

-- Table des métriques système
CREATE TABLE system_metrics (
    id          SERIAL PRIMARY KEY,
    server_id   VARCHAR(10) NOT NULL,
    cpu_pct     NUMERIC(5,2),
    mem_pct     NUMERIC(5,2),
    disk_pct    NUMERIC(5,2),
    recorded_at TIMESTAMP DEFAULT NOW()
);

-- Données initiales : utilisateurs
INSERT INTO users (username, email, role) VALUES
    ('admin',    'admin@infra-b2.local',   'admin'),
    ('deployer', 'deploy@infra-b2.local',  'deploy'),
    ('monitor',  'monitor@infra-b2.local', 'readonly'),
    ('alice',    'alice@infra-b2.local',   'user'),
    ('bob',      'bob@infra-b2.local',     'user');

-- Données initiales : logs d'accès simulés
INSERT INTO access_logs (server_id, client_ip, method, path, status_code, response_ms) VALUES
    ('web1', '10.0.0.1',  'GET', '/',          200, 12),
    ('web1', '10.0.0.2',  'GET', '/favicon',   404, 3),
    ('web2', '10.0.0.1',  'GET', '/',          200, 9),
    ('web2', '10.0.0.5',  'POST','/api/login', 200, 45),
    ('web1', '10.0.0.10', 'GET', '/',          200, 11);

-- Données initiales : métriques système
INSERT INTO system_metrics (server_id, cpu_pct, mem_pct, disk_pct) VALUES
    ('web1', 4.2,  32.1, 18.7),
    ('web2', 3.8,  30.5, 17.2),
    ('db',   12.5, 55.3, 22.1);

-- Vue utile pour les dashboards
CREATE VIEW active_sessions AS
SELECT
    server_id,
    COUNT(*) AS total_requests,
    AVG(response_ms)::INT AS avg_response_ms,
    SUM(CASE WHEN status_code >= 400 THEN 1 ELSE 0 END) AS errors
FROM access_logs
GROUP BY server_id;

-- Rôle en lecture seule pour les serveurs web (principe du moindre privilège)
CREATE ROLE web_readonly;
GRANT CONNECT ON DATABASE infradb TO web_readonly;
GRANT USAGE ON SCHEMA public TO web_readonly;
GRANT SELECT ON ALL TABLES IN SCHEMA public TO web_readonly;

CREATE USER web_user WITH PASSWORD 'web_pass_2024';
GRANT web_readonly TO web_user;
