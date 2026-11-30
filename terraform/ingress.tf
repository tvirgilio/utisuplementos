# ---------------------------------------------------------------------------
# IP público fixo do master.
# O DNS do domínio aponta para este IP; o Traefik roda em todos os nodes
# (DaemonSet com hostPort 80/443), então qualquer node atende.
# ---------------------------------------------------------------------------
resource "google_compute_address" "master_public" {
  count        = var.assign_public_ip ? 1 : 0
  name         = "${local.prefix}-master-public"
  region       = var.region
  address_type = "EXTERNAL"
}

# HTTP/HTTPS liberados para a internet (o SSH continua só via IAP).
resource "google_compute_firewall" "web" {
  name    = "${local.prefix}-allow-web"
  network = google_compute_network.vpc.id

  allow {
    protocol = "tcp"
    ports    = ["80", "443"]
  }

  source_ranges = ["0.0.0.0/0"]
  target_tags   = ["k8s-ingress"]
  description   = "HTTP/HTTPS do ingress controller"
}
