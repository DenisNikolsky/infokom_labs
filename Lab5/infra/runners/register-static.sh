#!/bin/sh
set -eu
CONFIG=/etc/gitlab-runner/config.toml
if [ ! -s "$CONFIG" ]; then
  if [ -z "${STATIC_RUNNER_TOKEN:-}" ] || [ "$STATIC_RUNNER_TOKEN" = "REPLACE_WITH_STATIC_GLRT_TOKEN" ]; then
    echo "STATIC_RUNNER_TOKEN is not configured. Create a runner in GitLab and set its glrt- token in infra/.env."
    while :; do sleep 3600; done
  fi
  gitlab-runner register --non-interactive \
    --url "${GITLAB_URL:-https://gitlab.example.local/}" \
    --token "$STATIC_RUNNER_TOKEN" \
    --tls-ca-file /etc/gitlab-runner/certs/gitlab.example.local.crt \
    --executor docker \
    --description "lab6-static-docker-runner" \
    --tag-list "static" \
    --run-untagged=false \
    --locked=false \
    --docker-image "alpine:3.20" \
    --docker-privileged \
    --docker-network-mode "lab-net" \
    --docker-volumes "/var/run/docker.sock:/var/run/docker.sock" \
    --docker-volumes "/cache"
fi
exec gitlab-runner run --working-directory=/home/gitlab-runner --user=gitlab-runner
