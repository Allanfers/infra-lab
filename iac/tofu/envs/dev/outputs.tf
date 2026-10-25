output "vms" {
  description = "VMs do ambiente (consumido pelo inventário próprio e pelo Ansible)."
  value = {
    for name, vm in local.vms : name => {
      ip         = vm.ip
      mac        = local.macs[name]
      vcpu       = module.vm[name].vcpu
      memory_mib = module.vm[name].memory_mib
      disk_gib   = module.vm[name].disk_gib
    }
  }
}

output "network" {
  description = "Rede do lab."
  value       = { name = libvirt_network.lab.name, cidr = local.network_cidr, gateway = local.gateway }
}
