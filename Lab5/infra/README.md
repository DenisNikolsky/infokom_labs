# Infrastructure files

- `docker-compose.yml`: GitLab CE, Keycloak, Grafana, Prometheus, nginx and static runner.
- `nginx/`: TLS reverse proxy and access rules.
- `gitlab/certs/`, `runners/certs/`: CA copies used by GitLab Omnibus and the static runner (created by `generate-certs.sh`).
- `keycloak/realm-export.json`: realm `team`, OIDC clients and demo user.
- `prometheus/`: GitLab scrape target and alert rules.
- `grafana/provisioning/`: Prometheus datasource and dashboard provisioning.
- `runners/dynamic-values.yaml`: Kubernetes executor configuration for ephemeral job pods.

See the repository root `README.md` for the complete setup and verification sequence.
