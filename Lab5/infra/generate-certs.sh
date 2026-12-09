#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/nginx/certs"
mkdir -p .
openssl req -x509 -nodes -newkey rsa:3072 -sha256 -days 825 \
  -keyout lab6-ca.key -out lab6-ca.crt \
  -subj "/CN=Lab6 Local CA" \
  -addext "basicConstraints=critical,CA:TRUE" \
  -addext "keyUsage=critical,keyCertSign,cRLSign"
openssl req -nodes -newkey rsa:2048 -keyout lab6.key -out lab6.csr \
  -subj "/CN=gitlab.example.local"
cat > san.ext <<'EOF'
subjectAltName=DNS:gitlab.example.local,DNS:registry.example.local,DNS:grafana.example.local,DNS:keycloak.example.local
extendedKeyUsage=serverAuth
keyUsage=digitalSignature,keyEncipherment
EOF
openssl x509 -req -in lab6.csr -CA lab6-ca.crt -CAkey lab6-ca.key -CAcreateserial \
  -out lab6.crt -days 825 -sha256 -extfile san.ext
rm -f lab6.csr san.ext lab6-ca.srl
chmod 600 lab6.key lab6-ca.key
mkdir -p "../../gitlab/certs" "../../runners/certs"
cp lab6-ca.crt "../../gitlab/certs/lab6-ca.crt"
cp lab6-ca.crt "../../runners/certs/gitlab.example.local.crt"
printf 'Certificates generated in %s\n' "$PWD"
