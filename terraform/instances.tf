# ---------------------------------------------------------------------------
# Token de bootstrap do kubeadm no formato <id>.<secret>, gerado pelo Terraform
# e com TTL 0 (não expira) para os workers poderem entrar a qualquer momento.
# ---------------------------------------------------------------------------
resource "random_string" "token_id" {
  length  = 6
  special = false
  upper   = false
  numeric = true
}

resource "random_string" "token_secret" {
  length  = 16
  special = false
  upper   = false
}

# IP interno fixo do master: os workers precisam conhecê-lo antes de existir
# (evita dependência circular e deixa o endpoint da API previsível).
resource "google_compute_address" "master" {
  name         = "${local.prefix}-master-ip"
  region       = var.region
  subnetwork   = google_compute_subnetwork.subnet.id
  address_type = "INTERNAL"
  address      = cidrhost(var.subnet_cidr, 10)
}

locals {
  bootstrap_token = "${random_string.token_id.result}.${random_string.token_secret.result}"

  letsencrypt_email = var.letsencrypt_email != "" ? var.letsencrypt_email : "admin@${var.domain_name}"

  # Substituição dos placeholders __X__ do script de bootstrap.
  bootstrap_base = replace(
    replace(
      replace(
        replace(
          replace(
            replace(
              replace(
                replace(
                  replace(
                    replace(
                      file("${path.module}/scripts/bootstrap.sh"),
                      "__K8S_SERIES__", var.k8s_series
                    ),
                    "__K8S_PKG_VERSION__", var.k8s_pkg_version
                  ),
                  "__POD_CIDR__", var.pod_cidr
                ),
                "__SERVICE_CIDR__", var.service_cidr
              ),
              "__TOKEN__", local.bootstrap_token
            ),
            "__CNI__", var.cni
          ),
          "__ALLOW_MASTER__", var.allow_workloads_on_master ? "true" : "false"
        ),
        "__ENABLE_INGRESS__", var.enable_ingress ? "true" : "false"
      ),
      "__LETSENCRYPT_EMAIL__", local.letsencrypt_email
    ),
    "__DOMAIN__", var.domain_name
  )

  # __ROLE__ e __MASTER_IP__ dependem do papel da VM.
  master_startup = replace(
    replace(local.bootstrap_base, "__ROLE__", "master"),
    "__MASTER_IP__", google_compute_address.master.address
  )

  worker_startup = replace(
    replace(local.bootstrap_base, "__ROLE__", "worker"),
    "__MASTER_IP__", google_compute_address.master.address
  )
}

resource "google_compute_instance" "master" {
  name         = "${local.prefix}-master"
  machine_type = var.master_machine_type
  zone         = var.zone
  tags         = ["k8s-master", "k8s-node", "k8s-ingress"]
  labels       = merge(local.labels, { role = "master" })

  boot_disk {
    initialize_params {
      image = var.image
      size  = var.boot_disk_size_gb
      type  = "pd-balanced"
    }
  }

  network_interface {
    network    = google_compute_network.vpc.id
    subnetwork = google_compute_subnetwork.subnet.id
    network_ip = google_compute_address.master.address

    dynamic "access_config" {
      for_each = var.assign_public_ip ? [1] : []
      content {
        nat_ip = google_compute_address.master_public[0].address
      }
    }
  }

  metadata = {
    role = "master"
  }

  metadata_startup_script = local.master_startup

  service_account {
    email  = google_service_account.node.email
    scopes = ["cloud-platform"]
  }

  scheduling {
    provisioning_model  = var.provisioning_model
    automatic_restart   = var.provisioning_model != "SPOT"
    preemptible         = false
    on_host_maintenance = var.provisioning_model == "SPOT" ? "TERMINATE" : "MIGRATE"
  }

  allow_stopping_for_update = true
}

resource "google_compute_instance" "worker" {
  count        = var.worker_count
  name         = format("%s-worker-%02d", local.prefix, count.index + 1)
  machine_type = var.worker_machine_type
  zone         = var.zone
  tags         = ["k8s-worker", "k8s-node", "k8s-ingress"]
  labels       = merge(local.labels, { role = "worker" })

  boot_disk {
    initialize_params {
      image = var.image
      size  = var.boot_disk_size_gb
      type  = "pd-balanced"
    }
  }

  network_interface {
    network    = google_compute_network.vpc.id
    subnetwork = google_compute_subnetwork.subnet.id

    dynamic "access_config" {
      for_each = var.assign_public_ip ? [1] : []
      content {}
    }
  }

  metadata = {
    role = "worker"
  }

  metadata_startup_script = local.worker_startup

  service_account {
    email  = google_service_account.node.email
    scopes = ["cloud-platform"]
  }

  scheduling {
    provisioning_model  = var.provisioning_model
    automatic_restart   = var.provisioning_model != "SPOT"
    preemptible         = false
    on_host_maintenance = var.provisioning_model == "SPOT" ? "TERMINATE" : "MIGRATE"
  }

  allow_stopping_for_update = true

  depends_on = [google_compute_instance.master]
}
