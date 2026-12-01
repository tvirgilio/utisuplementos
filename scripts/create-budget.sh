#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# Cria (ou atualiza) um alerta de orçamento no Cloud Billing.
#
# Uso:
#   ./scripts/create-budget.sh <BILLING_ACCOUNT_ID> [PROJECT_ID] [VALOR_USD]
#
# Exemplo:
#   ./scripts/create-budget.sh 01C1B8-FCE9C4-4D2228 utisup-lab 50
#
# Por que existe: o google_billing_budget do Terraform só roda depois que a
# conta de billing está aberta e o projeto criado. Este script resolve o
# alerta antes disso, ou sozinho, sem precisar de state.
# ---------------------------------------------------------------------------
set -euo pipefail

BILLING_ACCOUNT="${1:-}"
PROJECT_ID="${2:-utisup-lab}"
AMOUNT_USD="${3:-50}"

if [[ -z "$BILLING_ACCOUNT" ]]; then
  echo "Uso: $0 <BILLING_ACCOUNT_ID> [PROJECT_ID] [VALOR_USD]"
  echo
  echo "Contas de billing disponíveis:"
  gcloud billing accounts list --format='table(name,displayName,open)'
  exit 1
fi

# Remove o prefixo se veio no formato completo
BILLING_ACCOUNT="${BILLING_ACCOUNT#billingAccounts/}"

echo "==> Conta de billing: $BILLING_ACCOUNT"
echo "==> Projeto:          $PROJECT_ID"
echo "==> Teto mensal:      US\$ $AMOUNT_USD"
echo

# Confere se o projeto existe
if ! gcloud projects describe "$PROJECT_ID" >/dev/null 2>&1; then
  echo "ERRO: projeto '$PROJECT_ID' não existe ou você não tem acesso."
  echo "Crie com: gcloud projects create $PROJECT_ID"
  exit 1
fi

# Janela do mês corrente
START=$(date -u +"%Y-%m-01T00:00:00Z")
NEXT=$(date -u -d "$(date -u +%Y-%m-01) +1 month" +"%Y-%m-01T00:00:00Z" 2>/dev/null \
  || date -u -v+1m -j -f "%Y-%m-%d" "$(date -u +%Y-%m-01)" +"%Y-%m-01T00:00:00Z")

BUDGET_JSON=$(mktemp)
cat > "$BUDGET_JSON" <<JSON
{
  "displayName": "Orcamento utisup (US\$ ${AMOUNT_USD})",
  "budgetFilter": {
    "projects": ["projects/${PROJECT_ID}"],
    "calendarPeriod": "MONTH"
  },
  "amount": {
    "specifiedAmount": {
      "currencyCode": "USD",
      "units": "${AMOUNT_USD}"
    }
  },
  "thresholdRules": [
    { "thresholdPercent": 0.25 },
    { "thresholdPercent": 0.5 },
    { "thresholdPercent": 0.9 },
    { "thresholdPercent": 1.0 },
    { "thresholdPercent": 1.0, "spendBasis": "FORECASTED_SPEND" }
  ],
  "allUpdatesRule": {
    "disableDefaultIamRecipients": false
  }
}
JSON

echo "==> Criando orçamento..."
gcloud billing budgets create \
  --billing-account="$BILLING_ACCOUNT" \
  --budget-from-file="$BUDGET_JSON" \
  --format='table(name,displayName,amount.specifiedAmount.units)'

rm -f "$BUDGET_JSON"

echo
echo "==> Orçamentos existentes:"
gcloud billing budgets list \
  --billing-account="$BILLING_ACCOUNT" \
  --format='table(name,displayName,amount.specifiedAmount.units)'

echo
echo "Pronto. Os e-mails vão para os Billing Account Administrators + usuários"
echo "com o papel Billing Account Costs Manager."
