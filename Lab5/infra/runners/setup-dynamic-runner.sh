#!/usr/bin/env bash
set -euo pipefail
: "${DYNAMIC_RUNNER_TOKEN:?Export DYNAMIC_RUNNER_TOKEN with a glrt- token created in GitLab}"
: "${GITLAB_URL:=https://gitlab.example.local/}"
command -v kubectl >/dev/null || { echo "kubectl is required" >&2; exit 1; }
command -v helm >/dev/null || { echo "helm is required" >&2; exit 1; }
kubectl cluster-info >/dev/null
helm repo add gitlab https://charts.gitlab.io
helm repo update
TMP=$(mktemp)
trap 'rm -f "$TMP"' EXIT
sed -e "s|^gitlabUrl:.*|gitlabUrl: ${GITLAB_URL}|" \
    -e "s|^runnerToken:.*|runnerToken: \"${DYNAMIC_RUNNER_TOKEN}\"|" \
    "$(dirname "$0")/dynamic-values.yaml" > "$TMP"
kubectl create namespace gitlab-runner --dry-run=client -o yaml | kubectl apply -f -
CA_FILE="$(dirname "$0")/../nginx/certs/lab6-ca.crt"
if [ -f "$CA_FILE" ]; then
  kubectl create secret generic gitlab-runner-certs --namespace gitlab-runner \
    --from-file=gitlab.example.local.crt="$CA_FILE" --dry-run=client -o yaml | kubectl apply -f -
  helm upgrade --install lab6-dynamic-runner gitlab/gitlab-runner \
    --namespace gitlab-runner -f "$TMP" --set certsSecretName=gitlab-runner-certs
else
  echo "CA certificate not found: $CA_FILE. Run ../generate-certs.sh first." >&2
  exit 1
fi
echo "Dynamic Kubernetes runner installed. Jobs tagged 'dynamic' run in temporary pods."
