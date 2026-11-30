#!/usr/bin/env bash
# =============================================================================
# Bootstrap de Kubernetes (kubeadm) para VMs Compute Engine
# Gerado pelo Terraform: os placeholders __X__ são substituídos no plan.
# Roles: master | worker
# Log: /var/log/k8s-bootstrap.log
# =============================================================================
set -euo pipefail

ROLE="__ROLE__"
K8S_SERIES="__K8S_SERIES__"
K8S_PKG_VERSION="__K8S_PKG_VERSION__"
MASTER_IP="__MASTER_IP__"
POD_CIDR="__POD_CIDR__"
SERVICE_CIDR="__SERVICE_CIDR__"
TOKEN="__TOKEN__"
CNI="__CNI__"
ALLOW_MASTER_WORKLOADS="__ALLOW_MASTER__"
ENABLE_INGRESS="__ENABLE_INGRESS__"
LETSENCRYPT_EMAIL="__LETSENCRYPT_EMAIL__"
DOMAIN="__DOMAIN__"

LOG_FILE="/var/log/k8s-bootstrap.log"

# ---------------------------------------------------------------------------
# Fase 1 — copia a si mesmo para /opt e roda como serviço systemd sem timeout
# (startup-script do GCE tem limite de tempo; o serviço não).
# ---------------------------------------------------------------------------
if [ ! -x /opt/k8s/bootstrap.sh ]; then
  mkdir -p /opt/k8s
  cp "$0" /opt/k8s/bootstrap.sh
  chmod +x /opt/k8s/bootstrap.sh
  cat >/etc/systemd/system/k8s-bootstrap.service <<'UNIT'
[Unit]
Description=Kubernetes bootstrap (kubeadm)
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=/opt/k8s/bootstrap.sh
TimeoutStartSec=0
Restart=on-failure
RestartSec=60
StandardOutput=journal
StandardError=journal

[Install]
WantedBy=multi-user.target
UNIT
  systemctl daemon-reload
  systemctl enable --now k8s-bootstrap.service
  exit 0
fi

exec >>"$LOG_FILE" 2>&1
log() { echo "[$(date -u +%FT%TZ)] $*"; }
log "=== bootstrap iniciado (role=$ROLE, host=$(hostname)) ==="

# ---------------------------------------------------------------------------
# Kernel, swap e módulos
# ---------------------------------------------------------------------------
swapoff -a || true
sed -i '/[[:space:]]swap[[:space:]]/ s/^/#/' /etc/fstab || true

cat >/etc/modules-load.d/k8s.conf <<'EOF'
overlay
br_netfilter
EOF
modprobe overlay
modprobe br_netfilter

cat >/etc/sysctl.d/99-kubernetes.conf <<'EOF'
net.bridge.bridge-nf-call-iptables  = 1
net.bridge.bridge-nf-call-ip6tables = 1
net.ipv4.ip_forward                 = 1
EOF
sysctl --system >/dev/null

# ---------------------------------------------------------------------------
# containerd (repositório oficial do Docker) com SystemdCgroup
# ---------------------------------------------------------------------------
export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get install -y ca-certificates curl gnupg apt-transport-https jq

install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
chmod a+r /etc/apt/keyrings/docker.asc
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu $(. /etc/os-release && echo "$VERSION_CODENAME") stable" \
  >/etc/apt/sources.list.d/docker.list
apt-get update -y
apt-get install -y containerd.io

mkdir -p /etc/containerd
containerd config default >/etc/containerd/config.toml
sed -i 's/SystemdCgroup = false/SystemdCgroup = true/' /etc/containerd/config.toml
sed -i 's|sandbox_image = ".*"|sandbox_image = "registry.k8s.io/pause:3.10"|' /etc/containerd/config.toml
systemctl enable --now containerd
systemctl restart containerd

# ---------------------------------------------------------------------------
# kubelet / kubeadm / kubectl
# ---------------------------------------------------------------------------
curl -fsSL "https://pkgs.k8s.io/core:/stable:/v${K8S_SERIES}/deb/Release.key" \
  | gpg --dearmor --yes -o /etc/apt/keyrings/kubernetes-apt-keyring.gpg
echo "deb [signed-by=/etc/apt/keyrings/kubernetes-apt-keyring.gpg] https://pkgs.k8s.io/core:/stable:/v${K8S_SERIES}/deb/ /" \
  >/etc/apt/sources.list.d/kubernetes.list
apt-get update -y

if [ -n "$K8S_PKG_VERSION" ]; then
  PKGS="kubelet=${K8S_PKG_VERSION} kubeadm=${K8S_PKG_VERSION} kubectl=${K8S_PKG_VERSION}"
else
  PKGS="kubelet kubeadm kubectl"
fi
# shellcheck disable=SC2086
apt-get install -y $PKGS
apt-mark hold kubelet kubeadm kubectl
systemctl enable kubelet
log "pacotes instalados: $(kubeadm version -o short)"

# ===========================================================================
# Ingress controller (Traefik) + cert-manager (HTTPS via Let's Encrypt)
# ===========================================================================
install_ingress() {
  export KUBECONFIG=/etc/kubernetes/admin.conf

  if ! command -v helm >/dev/null 2>&1; then
    log "instalando helm"
    curl -fsSL https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash
  fi

  log "instalando Traefik (DaemonSet, hostPort 80/443 em todos os nodes)"
  mkdir -p /opt/k8s
  cat >/opt/k8s/traefik-values.yaml <<'YAML'
deployment:
  kind: DaemonSet

ingressClass:
  enabled: true
  isDefaultClass: true

service:
  type: ClusterIP

ports:
  web:
    port: 80
    hostPort: 80
    exposedPort: 80
  websecure:
    port: 443
    hostPort: 443
    exposedPort: 443

tolerations:
  - key: node-role.kubernetes.io/control-plane
    operator: Exists
    effect: NoSchedule
  - key: node-role.kubernetes.io/master
    operator: Exists
    effect: NoSchedule

resources:
  requests:
    cpu: 50m
    memory: 64Mi
  limits:
    memory: 256Mi
YAML

  helm repo add traefik https://traefik.github.io/charts >/dev/null 2>&1 || true
  helm repo update >/dev/null
  helm upgrade --install traefik traefik/traefik \
    --namespace traefik --create-namespace \
    --values /opt/k8s/traefik-values.yaml \
    --wait --timeout 10m

  log "instalando cert-manager"
  kubectl apply -f https://github.com/cert-manager/cert-manager/releases/latest/download/cert-manager.yaml

  for _ in $(seq 1 30); do
    kubectl -n cert-manager get deployment cert-manager-webhook >/dev/null 2>&1 && break
    sleep 5
  done
  kubectl -n cert-manager rollout status deployment/cert-manager --timeout=5m
  kubectl -n cert-manager rollout status deployment/cert-manager-webhook --timeout=5m
  kubectl wait --for=condition=Established --timeout=5m \
    crd/certificates.cert-manager.io crd/clusterissuers.cert-manager.io

  log "criando ClusterIssuer letsencrypt-prod (HTTP-01 via Traefik)"
  cat >/tmp/clusterissuer.yaml <<EOF
apiVersion: cert-manager.io/v1
kind: ClusterIssuer
metadata:
  name: letsencrypt-prod
spec:
  acme:
    server: https://acme-v02.api.letsencrypt.org/directory
    email: ${LETSENCRYPT_EMAIL}
    privateKeySecretRef:
      name: letsencrypt-prod
    solvers:
      - http01:
          ingress:
            ingressClassName: traefik
EOF

  for _ in $(seq 1 10); do
    kubectl apply -f /tmp/clusterissuer.yaml && break
    log "webhook do cert-manager ainda nao aceita o ClusterIssuer, tentando em 15s"
    sleep 15
  done

  kubectl get ingressclass || true
  log "ingress pronto para o dominio ${DOMAIN}"
}

# ===========================================================================
# MASTER
# ===========================================================================
if [ "$ROLE" = "master" ]; then
  if [ -f /etc/kubernetes/admin.conf ]; then
    log "control plane já inicializado, pulando kubeadm init"
  else
    log "kubeadm init (advertise=$MASTER_IP)"
    kubeadm init \
      --apiserver-advertise-address="$MASTER_IP" \
      --control-plane-endpoint="$MASTER_IP:6443" \
      --pod-network-cidr="$POD_CIDR" \
      --service-cidr="$SERVICE_CIDR" \
      --token "$TOKEN" \
      --token-ttl 0 \
      --cri-socket unix:///run/containerd/containerd.sock
    log "control plane inicializado"
  fi

  mkdir -p /home/ubuntu/.kube
  cp -f /etc/kubernetes/admin.conf /home/ubuntu/.kube/config
  chown -R ubuntu:ubuntu /home/ubuntu/.kube
  export KUBECONFIG=/etc/kubernetes/admin.conf

  if [ "$ALLOW_MASTER_WORKLOADS" = "true" ]; then
    kubectl taint nodes --all node-role.kubernetes.io/control-plane- || true
    log "taint do control plane removido (master também roda pods)"
  fi

  # CNI
  if [ "$CNI" = "flannel" ]; then
    log "instalando CNI flannel"
    kubectl apply -f https://github.com/flannel-io/flannel/releases/latest/download/kube-flannel.yml
  fi

  log "aguardando nodes ficarem Ready"
  for _ in $(seq 1 30); do
    READY=$(kubectl get nodes --no-headers 2>/dev/null | grep -c ' Ready' || true)
    [ "${READY:-0}" -ge 1 ] && break
    sleep 10
  done
  kubectl get nodes -o wide || true

  if [ "$ENABLE_INGRESS" = "true" ]; then
    install_ingress
  fi

  log "=== master pronto ==="

# ===========================================================================
# WORKER
# ===========================================================================
else
  if [ -f /etc/kubernetes/kubelet.conf ]; then
    log "node já ingressado no cluster, nada a fazer"
  else
    log "aguardando API server em https://$MASTER_IP:6443"
    for _ in $(seq 1 90); do
      if curl -sk --max-time 5 "https://$MASTER_IP:6443/healthz" | grep -q ok; then
        log "API server respondeu"
        break
      fi
      sleep 10
    done

    log "kubeadm join"
    for attempt in $(seq 1 20); do
      if kubeadm join "$MASTER_IP:6443" \
        --token "$TOKEN" \
        --discovery-token-unsafe-skip-ca-verification \
        --cri-socket unix:///run/containerd/containerd.sock; then
        log "join concluído (tentativa $attempt)"
        break
      fi
      log "join falhou (tentativa $attempt/20), nova tentativa em 30s"
      sleep 30
    done

    if [ ! -f /etc/kubernetes/kubelet.conf ]; then
      log "ERRO: node não conseguiu ingressar no cluster"
      exit 1
    fi
  fi
  log "=== worker pronto ==="
fi

touch /var/lib/k8s-bootstrap.done
log "=== bootstrap finalizado ==="
