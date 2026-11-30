#!/usr/bin/env bash
# Para todas as VMs do cluster (economiza o custo de CPU/RAM).
# Discos continuam sendo cobrados (~US$2/mês por VM de 20 GB).
#
# Uso:
#   ./scripts/stop-cluster.sh
#   PROJECT_ID=meu-projeto APP=utisup ENV=lab ZONE=us-central1-a ./scripts/stop-cluster.sh
set -euo pipefail

PROJECT_ID="${PROJECT_ID:-$(gcloud config get-value project 2>/dev/null)}"
APP="${APP:-utisup}"
ENV="${ENV:-lab}"
ZONE="${ZONE:-us-central1-a}"

echo "Parando VMs app=$APP env=$ENV zone=$ZONE (projeto $PROJECT_ID)..."
gcloud compute instances list \
  --project="$PROJECT_ID" \
  --zones="$ZONE" \
  --filter="labels.app=$APP AND labels.env=$ENV" \
  --format="value(name)" |
  while read -r vm; do
    [ -z "$vm" ] && continue
    echo "  -> stop $vm"
    gcloud compute instances stop "$vm" --zone="$ZONE" --project="$PROJECT_ID" --quiet
  done
echo "Pronto. Para religar: ./scripts/start-cluster.sh"
