#!/usr/bin/env bash
# =============================================================================
# Setup ÚNICO (roda na sua máquina, com gcloud autenticado) para deixar o
# projeto pronto para o Terraform rodar no GitHub Actions:
#   - habilita as APIs necessárias
#   - cria o bucket do state remoto
#   - cria a service account do Terraform
#   - cria o Workload Identity Pool/Provider para o GitHub (sem chave JSON)
#   - imprime os valores que você deve cadastrar no repositório
#
# Uso:
#   PROJECT_ID=meu-projeto ./scripts/bootstrap-gcp.sh
#   (REPO padrão: tvirgilio/utisuplementos)
# =============================================================================
set -euo pipefail

PROJECT_ID="${PROJECT_ID:?defina PROJECT_ID}"
REPO="${REPO:-tvirgilio/utisuplementos}"
REGION="${REGION:-us-central1}"
STATE_BUCKET="${STATE_BUCKET:-${PROJECT_ID}-tfstate}"
SA_NAME="${SA_NAME:-terraform-runner}"
POOL_ID="${POOL_ID:-github-pool}"
PROVIDER_ID="${PROVIDER_ID:-github-provider}"
STATE_PREFIX="${STATE_PREFIX:-k8s-lab}"

SA_EMAIL="${SA_NAME}@${PROJECT_ID}.iam.gserviceaccount.com"
PROJECT_NUMBER="$(gcloud projects describe "$PROJECT_ID" --format='value(projectNumber)')"

echo "==> Projeto: $PROJECT_ID ($PROJECT_NUMBER)"
gcloud config set project "$PROJECT_ID" >/dev/null

echo "==> Habilitando APIs (pode levar 1-2 min)"
gcloud services enable \
  compute.googleapis.com \
  cloudresourcemanager.googleapis.com \
  iam.googleapis.com \
  iamcredentials.googleapis.com \
  storage.googleapis.com \
  dns.googleapis.com \
  cloudbilling.googleapis.com \
  billingbudgets.googleapis.com \
  oslogin.googleapis.com \
  iap.googleapis.com \
  logging.googleapis.com \
  monitoring.googleapis.com

echo "==> Bucket de state: gs://$STATE_BUCKET"
if ! gcloud storage buckets describe "gs://$STATE_BUCKET" >/dev/null 2>&1; then
  gcloud storage buckets create "gs://$STATE_BUCKET" \
    --location="$REGION" \
    --uniform-bucket-level-access \
    --public-access-prevention
  gcloud storage buckets update "gs://$STATE_BUCKET" --versioning
fi

echo "==> Service account: $SA_EMAIL"
if ! gcloud iam service-accounts describe "$SA_EMAIL" >/dev/null 2>&1; then
  gcloud iam service-accounts create "$SA_NAME" \
    --display-name="Terraform runner (GitHub Actions)"
fi

for role in \
  roles/compute.admin \
  roles/dns.admin \
  roles/iam.serviceAccountAdmin \
  roles/iam.serviceAccountUser \
  roles/resourcemanager.projectIamAdmin; do
  echo "    bind $role"
  gcloud projects add-iam-policy-binding "$PROJECT_ID" \
    --member="serviceAccount:${SA_EMAIL}" \
    --role="$role" \
    --condition=None >/dev/null
done

echo "    bind roles/storage.admin (no bucket do state)"
gcloud storage buckets add-iam-policy-binding "gs://$STATE_BUCKET" \
  --member="serviceAccount:${SA_EMAIL}" \
  --role="roles/storage.admin" >/dev/null

echo "==> Workload Identity Federation para o GitHub"
if ! gcloud iam workload-identity-pools describe "$POOL_ID" --location=global >/dev/null 2>&1; then
  gcloud iam workload-identity-pools create "$POOL_ID" \
    --location=global \
    --display-name="GitHub Actions pool"
fi

if ! gcloud iam workload-identity-pools providers describe "$PROVIDER_ID" \
  --location=global --workload-identity-pool="$POOL_ID" >/dev/null 2>&1; then
  gcloud iam workload-identity-pools providers create-oidc "$PROVIDER_ID" \
    --location=global \
    --workload-identity-pool="$POOL_ID" \
    --display-name="GitHub OIDC" \
    --issuer-uri="https://token.actions.githubusercontent.com" \
    --attribute-mapping="google.subject=assertion.sub,attribute.repository=assertion.repository,attribute.ref=assertion.ref" \
    --attribute-condition="assertion.repository=='${REPO}'"
fi

echo "    permitindo que o repo $REPO impersonate a SA"
gcloud iam service-accounts add-iam-policy-binding "$SA_EMAIL" \
  --role="roles/iam.workloadIdentityUser" \
  --member="principalSet://iam.googleapis.com/projects/${PROJECT_NUMBER}/locations/global/workloadIdentityPools/${POOL_ID}/attribute.repository/${REPO}" \
  --condition=None >/dev/null

WIF_PROVIDER="projects/${PROJECT_NUMBER}/locations/global/workloadIdentityPools/${POOL_ID}/providers/${PROVIDER_ID}"

cat <<EOF

============================================================
Cadastre no GitHub (Settings > Secrets and variables > Actions)

Secrets:
  GCP_WORKLOAD_IDENTITY_PROVIDER = ${WIF_PROVIDER}
  GCP_SERVICE_ACCOUNT            = ${SA_EMAIL}

Variables:
  GCP_PROJECT_ID   = ${PROJECT_ID}
  TF_STATE_BUCKET  = ${STATE_BUCKET}
  TF_STATE_PREFIX  = ${STATE_PREFIX}
  DOMAIN_NAME      = utisuplementos.store
  LETSENCRYPT_EMAIL = seu-email@exemplo.com

Ou, com o GitHub CLI autenticado (na raiz do repositório):
  gh secret set GCP_WORKLOAD_IDENTITY_PROVIDER --body "${WIF_PROVIDER}"
  gh secret set GCP_SERVICE_ACCOUNT --body "${SA_EMAIL}"
  gh variable set GCP_PROJECT_ID --body "${PROJECT_ID}"
  gh variable set TF_STATE_BUCKET --body "${STATE_BUCKET}"
  gh variable set TF_STATE_PREFIX --body "${STATE_PREFIX}"
  gh variable set DOMAIN_NAME --body "utisuplementos.store"
  gh variable set LETSENCRYPT_EMAIL --body "seu-email@exemplo.com"

Backend local (se quiser rodar o Terraform da sua máquina):
  cd terraform
  printf 'bucket = "%s"\\nprefix = "%s"\\n' "${STATE_BUCKET}" "${STATE_PREFIX}" > backend.hcl
  terraform init -backend-config=backend.hcl
============================================================
EOF
