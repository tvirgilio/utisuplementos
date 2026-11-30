# Tráfego interno entre as VMs (API server 6443, etcd, kubelet, VXLAN do flannel, etc.)
resource "google_compute_firewall" "internal" {
  name    = "${local.prefix}-allow-internal"
  network = google_compute_network.vpc.id

  allow {
    protocol = "all"
  }

  source_ranges = [var.subnet_cidr]
  description   = "Comunicacao livre dentro da subnet do cluster"
}

# SSH apenas via Identity-Aware Proxy (não abre a porta 22 para a internet).
resource "google_compute_firewall" "ssh_iap" {
  name    = "${local.prefix}-allow-ssh"
  network = google_compute_network.vpc.id

  allow {
    protocol = "tcp"
    ports    = ["22"]
  }

  source_ranges = concat(["35.235.240.0/20"], var.ssh_source_ranges)
  target_tags   = ["k8s-node", "k8s-master"]
  description   = "SSH via IAP (+ ranges extras informados)"
}
