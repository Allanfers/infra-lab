output "name" {
  description = "Nome da VM."
  value       = libvirt_domain.vm.name
}

output "mac" {
  description = "MAC da placa de rede."
  value       = var.mac
}

output "vcpu" {
  description = "Número de vCPUs."
  value       = var.vcpu
}

output "memory_mib" {
  description = "Memória em MiB."
  value       = var.memory_mib
}

output "disk_gib" {
  description = "Tamanho do disco em GiB."
  value       = var.disk_gib
}
