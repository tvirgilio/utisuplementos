output "master_name" {
  description = "Nome da VM master."
  value       = google_compute_instance.master.name
}

output "master_internal_ip" {
  description = "IP interno do master (endpoint da API)."
  value       = google_compute_instance.master.network_interface[0].network_ip
}

output "master_public_ip" {
  description = "IP público do master (vazio se assign_public_ip = false)."
  value       = try(google_compute_instance.master.network_interface[0].access_config[0].nat_ip, "")
}

output "worker_names" {
  description = "Nomes das VMs worker."
  value       = google_compute_instance.worker[*].name
}

output "worker_internal_ips" {
  description = "IPs internos dos workers."
  value       = google_compute_instance.worker[*].network_interface[0].network_ip
}

output "bootstrap_token" {
  description = "Token de join do kubeadm (sensível)."
  value       = local.bootstrap_token
  sensitive   = true
}

output "join_command" {
  description = "Comando para adicionar um novo node manualmente."
  value       = "sudo kubeadm join ${google_compute_instance.master.network_interface[0].network_ip}:6443 --token ${local.bootstrap_token} --discovery-token-unsafe-skip-ca-verification --cri-socket unix:///run/containerd/containerd.sock"
  sensitive   = true
}

output "ssh_master" {
  description = "Comando para acessar o master via IAP (sem abrir porta 22 na internet)."
  value       = "gcloud compute ssh ${google_compute_instance.master.name} --zone=${var.zone} --tunnel-through-iap"
}

output "kubectl_hint" {
  description = "Como usar o kubectl da sua máquina apontando para o cluster."
  value       = "gcloud compute ssh ${google_compute_instance.master.name} --zone=${var.zone} --tunnel-through-iap -- -L 6443:localhost:6443  (em outro terminal: export KUBECONFIG=./kubeconfig && kubectl get nodes)"
}

output "ingress_ip" {
  description = "IP público para onde o domínio deve apontar (A record)."
  value       = try(google_compute_address.master_public[0].address, "")
}

output "domain" {
  description = "Domínio configurado para o Ingress."
  value       = var.domain_name
}

output "dns_nameservers" {
  description = "Nameservers do Cloud DNS — configure estes no seu registrador se manage_dns = true."
  value       = try(google_dns_managed_zone.main[0].name_servers, [])
}

output "ingress_hint" {
  description = "Como testar o domínio depois do apply."
  value       = "kubectl apply -f k8s/examples/ && curl -v https://demo.${var.domain_name}"
}

output "estimated_monthly_cost_note" {
  description = "Lembrete de custo."
  value       = "4 VMs ${var.provisioning_model}: consulte https://cloud.google.com/products/calculator — pare as VMs quando não usar (disco + IP fixo continuam cobrando)."
}
