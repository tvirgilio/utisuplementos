# ---------------------------------------------------------------------------
# Projeto / localização
# ---------------------------------------------------------------------------
variable "project_id" {
  description = "ID do projeto GCP."
  type        = string
}

variable "region" {
  description = "Região GCP. us-central1 é uma das mais baratas; southamerica-east1 (SP) custa ~30% mais."
  type        = string
  default     = "us-central1"
}

variable "zone" {
  description = "Zona GCP (todas as 4 VMs ficam na mesma zona para evitar custo de tráfego entre zonas)."
  type        = string
  default     = "us-central1-a"
}

variable "project_name" {
  description = "Prefixo curto usado em nomes e labels (minúsculo, sem espaços)."
  type        = string
  default     = "utisup"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,20}$", var.project_name))
    error_message = "Use 2 a 21 caracteres: letras minúsculas, números e hífen."
  }
}

variable "environment" {
  description = "Sufixo de ambiente (dev, lab, prod...)."
  type        = string
  default     = "lab"
}

# ---------------------------------------------------------------------------
# Máquinas (custo)
# ---------------------------------------------------------------------------
variable "master_machine_type" {
  description = "Tipo da VM master. e2-medium (2 vCPU / 4 GB) é o mínimo confortável para o control plane."
  type        = string
  default     = "e2-medium"
}

variable "worker_machine_type" {
  description = "Tipo das VMs worker. e2-small (2 vCPU / 2 GB) é o mais barato que aguenta rodar pods."
  type        = string
  default     = "e2-small"
}

variable "worker_count" {
  description = "Quantidade de workers (o total do ambiente é worker_count + 1 master)."
  type        = number
  default     = 3

  validation {
    condition     = var.worker_count >= 1 && var.worker_count <= 5
    error_message = "Use entre 1 e 5 workers."
  }
}

variable "provisioning_model" {
  description = "STANDARD (estável) ou SPOT (até ~70% mais barato, mas a VM pode ser desligada pelo Google)."
  type        = string
  default     = "STANDARD"

  validation {
    condition     = contains(["STANDARD", "SPOT"], var.provisioning_model)
    error_message = "Use STANDARD ou SPOT."
  }
}

variable "boot_disk_size_gb" {
  description = "Tamanho do disco de boot (GB, pd-balanced). 20 GB é suficiente para o lab."
  type        = number
  default     = 20
}

variable "image" {
  description = "Imagem de boot (Ubuntu 24.04 LTS)."
  type        = string
  default     = "ubuntu-os-cloud/ubuntu-2404-lts-amd64"
}

# ---------------------------------------------------------------------------
# Kubernetes
# ---------------------------------------------------------------------------
variable "k8s_series" {
  description = "Série do repositório pkgs.k8s.io (ex.: 1.33). Veja https://kubernetes.io/releases/"
  type        = string
  default     = "1.33"
}

variable "k8s_pkg_version" {
  description = "Versão exata dos pacotes (ex.: 1.33.4-1.1). Vazio = última da série."
  type        = string
  default     = ""
}

variable "pod_cidr" {
  description = "CIDR dos pods (deve casar com o CNI)."
  type        = string
  default     = "10.244.0.0/16"
}

variable "service_cidr" {
  description = "CIDR dos Services."
  type        = string
  default     = "10.96.0.0/12"
}

variable "cni" {
  description = "CNI instalado pelo master: flannel ou none."
  type        = string
  default     = "flannel"

  validation {
    condition     = contains(["flannel", "none"], var.cni)
    error_message = "Use flannel ou none."
  }
}

variable "allow_workloads_on_master" {
  description = "Remove o taint do control plane para o master também rodar pods (útil em lab pequeno)."
  type        = bool
  default     = false
}

# ---------------------------------------------------------------------------
# Rede / acesso
# ---------------------------------------------------------------------------
variable "subnet_cidr" {
  description = "CIDR da subnet (VMs + pods de serviço interno)."
  type        = string
  default     = "10.128.0.0/20"
}

variable "ssh_source_ranges" {
  description = "Origens extras liberadas para SSH (ex.: [\"203.0.113.10/32\"]). O range do IAP já é liberado sempre."
  type        = list(string)
  default     = []
}

variable "assign_public_ip" {
  description = "IP público efêmero nas VMs (necessário para baixar pacotes/imagens). Custa ~US$0,005/h por VM."
  type        = bool
  default     = true
}

# ---------------------------------------------------------------------------
# Domínio / Ingress
# ---------------------------------------------------------------------------
variable "domain_name" {
  description = "Domínio usado pelo Ingress (apex e subdomínios)."
  type        = string
  default     = "utisuplementos.store"
}

variable "manage_dns" {
  description = "Cria a zona no Cloud DNS + registros A (apex e wildcard). Se false, crie o DNS no seu registrador."
  type        = bool
  default     = true
}

variable "enable_ingress" {
  description = "Instala Traefik (ingress controller) e cert-manager no bootstrap do master."
  type        = bool
  default     = true
}

variable "letsencrypt_email" {
  description = "E-mail do Let's Encrypt (avisos de expiração). Vazio = admin@<domain_name>."
  type        = string
  default     = ""
}

# ---------------------------------------------------------------------------
# Orçamento (opcional)
# ---------------------------------------------------------------------------
variable "billing_account" {
  description = "ID da conta de billing. Se vazio, nenhum alerta de orçamento é criado."
  type        = string
  default     = ""
}

variable "budget_amount_usd" {
  description = "Valor do alerta de orçamento em USD."
  type        = number
  default     = 50
}
