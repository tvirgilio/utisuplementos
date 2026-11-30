# ---------------------------------------------------------------------------
# Cloud DNS para o domínio do cluster.
#
# manage_dns = true  -> cria a zona e os registros A (apex + wildcard).
#                       Depois troque os nameservers no seu registrador pelos
#                       valores do output `dns_nameservers`.
# manage_dns = false -> crie você mesmo, no seu provedor de DNS:
#                       A  utisuplementos.store      -> IP do output `ingress_ip`
#                       A  *.utisuplementos.store    -> IP do output `ingress_ip`
# ---------------------------------------------------------------------------
resource "google_dns_managed_zone" "main" {
  count       = var.manage_dns && var.assign_public_ip ? 1 : 0
  name        = replace(var.domain_name, ".", "-")
  dns_name    = "${var.domain_name}."
  description = "Zona DNS do cluster ${local.prefix}"
  visibility  = "public"
}

resource "google_dns_record_set" "apex" {
  count        = var.manage_dns && var.assign_public_ip ? 1 : 0
  managed_zone = google_dns_managed_zone.main[0].name
  name         = "${var.domain_name}."
  type         = "A"
  ttl          = 300
  rrdatas      = [google_compute_address.master_public[0].address]
}

# *.utisuplementos.store -> mesmo IP, para qualquer subdomínio que você usar
# em um Ingress (ex.: app.utisuplementos.store, api.utisuplementos.store).
resource "google_dns_record_set" "wildcard" {
  count        = var.manage_dns && var.assign_public_ip ? 1 : 0
  managed_zone = google_dns_managed_zone.main[0].name
  name         = "*.${var.domain_name}."
  type         = "A"
  ttl          = 300
  rrdatas      = [google_compute_address.master_public[0].address]
}
