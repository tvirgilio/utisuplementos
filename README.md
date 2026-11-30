# utisuplementos.store — Cluster Kubernetes na GCP (4 VMs, Terraform + GitHub Actions)

Ambiente de laboratório com **4 VMs Compute Engine** que você gerencia, um
**ingress controller** e **HTTPS automático** para o domínio
`utisuplementos.store`.

Repositório: **https://github.com/tvirgilio/utisuplementos**

```
                          Internet
                             │  (80/443 → ingress | SSH só via IAP)
        ┌────────────────────┴─────────────────────────────────┐
        │                VPC: utisup-lab-vpc                    │
        │              Subnet: 10.128.0.0/20                    │
        │                                                       │
        │   IP fixo 34.x.x.x  ──────────┐                       │
        │                               ▼                       │
        │  ┌──────────────────┐   ┌──────────────────────────┐  │
        │  │ master 10.128.0.10│  │ worker-01/02/03          │  │
        │  │ e2-medium         │  │ e2-small                 │  │
        │  │ kubeadm init      │◄─┤ kubeadm join (auto)      │  │
        │  │ Traefik (hostPort │  │ Traefik (hostPort 80/443)│  │
        │  │ 80/443) +         │  │ + pods da aplicação      │  │
        │  │ cert-manager      │  │                          │  │
        │  └──────────────────┘   └──────────────────────────┘  │
        └───────────────────────────────────────────────────────┘

  DNS: utisuplementos.store      A → IP fixo
       *.utisuplementos.store    A → IP fixo
```

- **1 master** (`kubeadm init`) + **3 workers** (`kubeadm join` automático)
- **Traefik** como ingress controller (DaemonSet com `hostPort` 80/443 em todos os nodes)
- **cert-manager** + Let's Encrypt (HTTP-01) para HTTPS automático
- **Cloud DNS** opcional (apex + wildcard) e IP público **fixo**
- Todo o provisionamento via **Terraform** executado pelo **GitHub Actions**
  com Workload Identity Federation (sem chave JSON no repositório)

> Por que Traefik e não `ingress-nginx`: o projeto `ingress-nginx` foi
> descontinuado em 2026 (sem novos releases nem correções de segurança).
> O Traefik usa os mesmos recursos `Ingress` da API do Kubernetes, então
> tutoriais de nginx continuam válidos trocando `ingressClassName: nginx`
> por `ingressClassName: traefik`.

---

## 1. Custo estimado (us-central1, aproximado)

| Item | Unitário | Qtd | Mensal |
|---|---|---|---|
| `e2-medium` (master) | ~US$ 24,50 | 1 | ~US$ 24,50 |
| `e2-small` (workers) | ~US$ 12,30 | 3 | ~US$ 36,90 |
| Disco `pd-balanced` 20 GB | ~US$ 2,00 | 4 | ~US$ 8,00 |
| IP público (1 fixo + 3 efêmeros) | ~US$ 3,65 | 4 | ~US$ 14,60 |
| **Total ligado (STANDARD)** | | | **≈ US$ 84/mês** |
| **Total ligado (SPOT)** | compute −70% | | **≈ US$ 40/mês** |
| **VMs paradas** | discos + IP fixo reservado | | **≈ US$ 15/mês** |

> Com US$ 200 de crédito: **~2,4 meses** ligado 24/7, **~5 meses** em SPOT, ou
> **~13 meses** parando as VMs quando não estiver usando.
>
> `southamerica-east1` (São Paulo) custa ~30% mais. Para trocar, mude `region`
> e `zone` no `terraform.tfvars`.

**Regras de ouro para não queimar o crédito:**
1. Configure o alerta de orçamento (`billing_account` + `budget_amount_usd`).
2. `./scripts/stop-cluster.sh` no fim do dia, `./scripts/start-cluster.sh` para voltar.
3. `provisioning_model = "SPOT"` se não se importar com interrupções.
4. `terraform destroy` quando terminar o estudo.

---

## 2. Estrutura

```
.
├── .github/workflows/
│   ├── terraform.yml          # fmt, init, validate, plan (PR) e apply (main)
│   └── destroy.yml            # destroy manual com confirmação
├── k8s/examples/
│   ├── demo-app.yaml          # app de teste + Ingress com TLS
│   └── redirect-middleware.yaml
├── scripts/
│   ├── bootstrap-gcp.sh       # setup único: APIs, bucket de state, SA, WIF
│   ├── start-cluster.sh       # liga as 4 VMs (master primeiro)
│   └── stop-cluster.sh        # desliga as 4 VMs
└── terraform/
    ├── versions.tf            # providers + backend GCS
    ├── providers.tf
    ├── variables.tf
    ├── network.tf             # VPC, subnet, service account
    ├── firewall.tf            # interno + SSH via IAP
    ├── ingress.tf             # IP público fixo + firewall 80/443
    ├── dns.tf                 # zona Cloud DNS + A (apex e wildcard)
    ├── instances.tf           # 1 master + N workers + token do kubeadm
    ├── budget.tf              # alerta de orçamento (opcional)
    ├── outputs.tf
    ├── backend.hcl.example
    ├── terraform.tfvars.example
    └── scripts/bootstrap.sh   # roda dentro de cada VM (kubeadm + Traefik + cert-manager)
```

---

## 3. Pré-requisitos

- Conta GCP com billing ativo e crédito disponível
- [gcloud CLI](https://cloud.google.com/sdk/docs/install) autenticado:
  ```bash
  gcloud auth login
  gcloud auth application-default login   # só se for rodar Terraform local
  ```
- [git](https://git-scm.com/downloads) (ou GitHub Desktop)
- Terraform ≥ 1.6 **somente** se quiser rodar local (o CI já tem)

---

## 4. Passo 1 — Preparar o projeto GCP (uma vez)

```bash
PROJECT_ID=seu-projeto-gcp ./scripts/bootstrap-gcp.sh
```

O `REPO` já vem como `tvirgilio/utisuplementos`. O script:
- habilita as APIs (Compute, IAM, Storage, DNS, Billing Budgets…)
- cria o bucket `gs://<projeto>-tfstate` para o state do Terraform
- cria a service account `terraform-runner` com as permissões necessárias
- cria o Workload Identity Pool/Provider restrito **a esse repositório**
- imprime os **secrets** e **variables** para cadastrar no GitHub

> Para o alerta de orçamento funcionar, a SA do Terraform precisa de
> `roles/billing.admin` na **conta de billing** (não no projeto):
> ```bash
> gcloud billing accounts list
> gcloud billing accounts add-iam-policy-binding <BILLING_ID> \
>   --member="serviceAccount:terraform-runner@<PROJETO>.iam.gserviceaccount.com" \
>   --role="roles/billing.admin"
> ```

---

## 5. Passo 2 — Configurar o GitHub

Em `github.com/tvirgilio/utisuplementos` → **Settings → Secrets and variables → Actions**

| Tipo | Nome | Valor |
|---|---|---|
| Secret | `GCP_WORKLOAD_IDENTITY_PROVIDER` | saída do bootstrap |
| Secret | `GCP_SERVICE_ACCOUNT` | saída do bootstrap |
| Variable | `GCP_PROJECT_ID` | seu projeto |
| Variable | `TF_STATE_BUCKET` | `<projeto>-tfstate` |
| Variable | `TF_STATE_PREFIX` | `k8s-lab` |
| Variable | `DOMAIN_NAME` | `utisuplementos.store` |
| Variable | `LETSENCRYPT_EMAIL` | seu e-mail |

Ou via CLI (o script imprime os comandos prontos):

```bash
gh secret set GCP_WORKLOAD_IDENTITY_PROVIDER --body "..."
gh secret set GCP_SERVICE_ACCOUNT --body "..."
gh variable set GCP_PROJECT_ID --body "seu-projeto"
gh variable set TF_STATE_BUCKET --body "seu-projeto-tfstate"
gh variable set TF_STATE_PREFIX --body "k8s-lab"
gh variable set DOMAIN_NAME --body "utisuplementos.store"
gh variable set LETSENCRYPT_EMAIL --body "seu-email@exemplo.com"
```

---

## 6. Passo 3 — Provisionar

```bash
git init
git add .
git commit -m "feat: cluster k8s + ingress para utisuplementos.store"
git branch -M main
git remote add origin git@github.com:tvirgilio/utisuplementos.git
git push -u origin main
```

- **Pull request** → `fmt`, `validate`, `plan` e comentário com o plano.
- **Push na `main`** → `apply`.
- **Actions → Terraform → Run workflow** (`action=apply`) → aplica manualmente.

Tempo: ~3–5 min para as VMs, +3–5 min para o cluster, +2–3 min para Traefik e
cert-manager (tudo em background via serviço systemd, com retry).

### Rodar local (opcional)

```bash
cd terraform
cp terraform.tfvars.example terraform.tfvars   # ajuste project_id / e-mail
cp backend.hcl.example backend.hcl             # ajuste o bucket
terraform init -backend-config=backend.hcl
terraform plan
terraform apply
```

---

## 7. Passo 4 — Apontar o domínio

Depois do `apply`:

```bash
terraform -chdir=terraform output ingress_ip
terraform -chdir=terraform output dns_nameservers
```

**Opção A — Cloud DNS (`manage_dns = true`, padrão)**
1. O Terraform já criou a zona e os registros `A` para
   `utisuplementos.store` e `*.utisuplementos.store`.
2. No painel do seu registrador, troque os **nameservers** pelos 4 valores de
   `dns_nameservers` (algo como `ns-cloud-a1.googledomains.com`).
3. Propagação: de minutos a algumas horas.

**Opção B — DNS no registrador (`manage_dns = false`)**
Crie manualmente:

| Tipo | Nome | Valor |
|---|---|---|
| A | `@` (apex) | IP do `ingress_ip` |
| A | `*` (wildcard) | IP do `ingress_ip` |

> Se usar Cloudflare, deixe o registro como **DNS only** (nuvem cinza) para o
> Let's Encrypt HTTP-01 funcionar sem interferência.

Confira antes de testar o HTTPS:

```bash
dig +short utisuplementos.store
dig +short demo.utisuplementos.store
```

---

## 8. Passo 5 — Subir um Ingress

```bash
# no master (ou com kubeconfig local)
kubectl apply -f k8s/examples/          # middleware de redirect + app de teste
kubectl -n demo get ingress,certificate
kubectl -n demo describe certificate demo-utisuplementos-tls
curl -v https://demo.utisuplementos.store
```

O certificado é emitido sozinho porque a Ingress tem:

```yaml
metadata:
  annotations:
    cert-manager.io/cluster-issuer: letsencrypt-prod
spec:
  ingressClassName: traefik
  tls:
    - hosts: [demo.utisuplementos.store]
      secretName: demo-utisuplementos-tls
```

Para o seu próprio app, basta trocar `host`, o `service` do backend e a porta.
Use qualquer subdomínio (`app.`, `api.`, `loja.`…) — o wildcard já resolve.

> **Importante:** o wildcard no DNS resolve qualquer subdomínio, mas o
> certificado é emitido **por host** via HTTP-01. Um certificado wildcard
> exigiria DNS-01 (outro tipo de configuração no cert-manager).

---

## 9. Passo 6 — Acessar o cluster

```bash
gcloud compute ssh utisup-lab-master --zone=us-central1-a --tunnel-through-iap

# dentro do master:
kubectl get nodes -o wide
kubectl get pods -A
kubectl -n traefik get pods
```

`kubectl` da sua máquina, via túnel na 6443:

```bash
# terminal 1
gcloud compute ssh utisup-lab-master --zone=us-central1-a --tunnel-through-iap -- -L 6443:localhost:6443

# terminal 2
gcloud compute scp utisup-lab-master:/home/ubuntu/.kube/config ./kubeconfig --zone=us-central1-a --tunnel-through-iap
# edite o server para https://127.0.0.1:6443
export KUBECONFIG=./kubeconfig
kubectl get nodes
```

---

## 10. Parar / religar / destruir

```bash
./scripts/stop-cluster.sh    # desliga tudo (paga disco + IP fixo)
./scripts/start-cluster.sh   # religa (master primeiro)
```

Destruir tudo:

```bash
cd terraform && terraform destroy
# ou GitHub: Actions → Terraform Destroy → Run workflow → digite "destroy"
```

---

## 11. Como funciona o bootstrap (sem SSH manual)

Cada VM recebe um `startup-script` gerado pelo Terraform com o papel
(`master`/`worker`), o IP interno fixo do master (`10.128.0.10`) e um token de
join gerado pelo provider `random` (TTL 0, não expira):

1. O script se copia para `/opt/k8s/bootstrap.sh` e se registra como serviço
   systemd (`TimeoutStartSec=0`), então roda sem o limite do startup-script.
2. Instala `containerd` (`SystemdCgroup=true`) e `kubelet/kubeadm/kubectl`.
3. **master**: `kubeadm init`, instala o CNI flannel, copia o kubeconfig para
   `/home/ubuntu/.kube/config`, instala **helm**, **Traefik** (DaemonSet,
   `hostPort` 80/443, tolerando o taint do control plane) e **cert-manager** +
   `ClusterIssuer letsencrypt-prod`.
4. **worker**: espera `https://10.128.0.10:6443/healthz` e roda `kubeadm join`
   com retry de até 20 tentativas.

Logs:

```bash
gcloud compute ssh <vm> --zone=us-central1-a --tunnel-through-iap -- \
  "sudo tail -f /var/log/k8s-bootstrap.log"
```

---

## 12. Ajustes comuns

| Quero… | Onde |
|---|---|
| Trocar região/zona | `region` / `zone` em `terraform.tfvars` |
| Mais/menos workers | `worker_count` (1–5) |
| Cluster mais barato | `provisioning_model = "SPOT"` |
| Rodar pods no master | `allow_workloads_on_master = true` |
| Outra versão do Kubernetes | `k8s_series` (ex.: `"1.32"`, `"1.33"`) |
| SSH do meu IP | `ssh_source_ranges = ["SEU_IP/32"]` |
| Sem IP público (exige NAT) | `assign_public_ip = false` — **atenção**: sem IP público não há internet nem ingress |
| Trocar o domínio | `domain_name` |
| Desligar ingress/cert-manager | `enable_ingress = false` |
| Alerta de gasto | `billing_account` + `budget_amount_usd` |

---

## 13. Problemas comuns

**`curl https://demo.utisuplementos.store` retorna 404/timeout**
→ Veja `dig +short demo.utisuplementos.store` (tem que retornar o `ingress_ip`).
→ `kubectl -n traefik get pods` e `kubectl -n demo get ingress`.

**Certificado preso em `False` / `Issuing`**
```bash
kubectl -n demo describe certificate demo-utisuplementos-tls
kubectl -n demo get challenges
kubectl -n demo describe challenge
```
Causas: DNS ainda não propagou, porta 80 bloqueada (confira a regra
`utisup-lab-allow-web`) ou limite de taxa do Let's Encrypt (use
`letsencrypt-staging` enquanto testa).

**`apt` falha nas VMs / imagens não baixam**
→ As VMs precisam de saída para internet: mantenha `assign_public_ip = true`.

**Worker não entra no cluster**
→ `/var/log/k8s-bootstrap.log`. Normalmente é o master ainda inicializando; o
retry resolve.

**Mudei o `pod_cidr` e os pods ficam `ContainerCreating`**
→ O flannel tem o CIDR no ConfigMap `kube-flannel-cfg`; ajuste `net-conf.json`.

**`terraform init` reclama do backend**
→ `backend "gcs" {}` é parcial: passe `-backend-config=backend.hcl` (local) ou
as `-backend-config` do workflow (CI).

**Crédito acabando rápido**
→ `stop-cluster.sh` no fim do dia e confira o alerta de orçamento.
