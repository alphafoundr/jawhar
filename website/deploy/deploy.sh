#!/usr/bin/env bash
# Build the Jawhar site image here and run it on apex-temp.
# Usage, from the repo root on a machine with Docker and gcloud: website/deploy/deploy.sh
set -euo pipefail
cd "$(dirname "$0")/.."
SHA=$(git rev-parse --short HEAD)
TAG="jawhar-site:$SHA"
ZONE=europe-southwest1-a
docker build -t "$TAG" .
TMP=$(mktemp -d)
docker save "$TAG" | gzip -1 > "$TMP/image.tar.gz"
gcloud compute scp --zone=$ZONE "$TMP/image.tar.gz" deploy/compose.yml apex-temp:/tmp/
rm -rf "$TMP"
gcloud compute ssh apex-temp --zone=$ZONE --command "set -e
sudo mkdir -p /opt/jawhar-site
sudo install -m 644 /tmp/compose.yml /opt/jawhar-site/compose.yml
gunzip -c /tmp/image.tar.gz | sudo docker load
rm -f /tmp/image.tar.gz /tmp/compose.yml
cd /opt/jawhar-site
if sudo docker image inspect jawhar-site:current >/dev/null 2>&1; then sudo docker tag jawhar-site:current jawhar-site:previous; fi
sudo docker tag $TAG jawhar-site:current
sudo docker compose -p jawhar-site up -d --wait
for i in \$(seq 1 20); do curl -fsS -o /dev/null http://127.0.0.1:3050/ && break; sleep 2; done
curl -fsS -o /dev/null -w 'site %{http_code}\n' http://127.0.0.1:3050/
sudo docker images jawhar-site --format '{{.Tag}}' | grep -vE '^(current|previous|$SHA)$' | xargs -r -I{} sudo docker rmi jawhar-site:{} || true"
echo "deployed $TAG"
