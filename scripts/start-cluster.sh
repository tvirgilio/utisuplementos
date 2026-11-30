#!/usr/bin/env bash
# Liga novamente todas as VMs do cluster.
# O master sobe primeiro; os workers são ligados em seguida.
#
# Uso:
#   ./scripts/start-cluster.sh
set -euo pipefail

PROJECT_ID="${PROJECT_ID:-$(gcloud config get-value project 2>/dev/null)}"
APP="${APP:-utisup}"
ENV="${ENV:-lab}"
ZONE="${ZONE:-us-central1-a}"

echo "Ligando VMs app=$APP env=$ENV zone=$ZONE (projeto $PROJECT_ID)..."

MASTER=$(gcloud compute instances list --project="$PROJECT_ID" --zones="$ZONE" \
  --filter="labels.app=$APP AND labels.env=$ENV AND labels.role=master" --format="value(name)")
WORKERS=$(gcloud compute instances list --project="$PROJECT_ID" --zones="$ZONE" \
  --filter="labels.app=$APP AND labels.env=$ENV AND labels.role=worker" --format="value(name)")

for vm in $MASTER; do
  echo "  -> start $vm (master)"
  gcloud compute instances start "$vm" --zone="$ZONE" --project="$PROJECT_ID" --quiet
done

sleep 20

for vm in $WORKERS; do
  echo "  -> start $vm (worker)"
  gcloud compute instances start "$vm" --zone="$ZONE" --project="$PROJECT_ID" --quiet
done

echo "Pronto. Aguarde ~1-2 min e rode: kubectl get nodes"
