locals {
  prefix = "${var.project_name}-${var.environment}"

  labels = {
    app        = var.project_name
    env        = var.environment
    managed-by = "terraform"
    stack      = "kubeadm"
  }
}

resource "google_compute_network" "vpc" {
  name                    = "${local.prefix}-vpc"
  auto_create_subnetworks = false
  routing_mode            = "REGIONAL"
}

resource "google_compute_subnetwork" "subnet" {
  name                     = "${local.prefix}-subnet"
  ip_cidr_range            = var.subnet_cidr
  region                   = var.region
  network                  = google_compute_network.vpc.id
  private_ip_google_access = true
}

# Service account dedicada das VMs (mínimo de permissões: só logs e métricas).
resource "google_service_account" "node" {
  account_id   = "${var.project_name}-${var.environment}-node"
  display_name = "Service account das VMs do cluster ${local.prefix}"
}

resource "google_project_iam_member" "node_logging" {
  project = var.project_id
  role    = "roles/logging.logWriter"
  member  = "serviceAccount:${google_service_account.node.email}"
}

resource "google_project_iam_member" "node_monitoring" {
  project = var.project_id
  role    = "roles/monitoring.metricWriter"
  member  = "serviceAccount:${google_service_account.node.email}"
}
