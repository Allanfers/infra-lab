# Registro das VMs no NetBox: o que o OpenTofu cria aqui existe também no inventário.
# tofu destroy remove as VMs do libvirt e do NetBox juntos.

locals {
  interface_name = "enp1s0" # nome da placa virtio no Ubuntu (máquina q35)
}

resource "netbox_tag" "opentofu" {
  name        = "opentofu"
  slug        = "opentofu"
  description = "Objeto gerenciado pelo OpenTofu (iac/tofu): não editar à mão"
  color_hex   = "7b1fa2"
}

# Uma tag por função: o inventário dinâmico do Ansible (fase 3) agrupa por elas.
resource "netbox_tag" "role" {
  for_each = toset([for vm in local.vms : vm.role])

  name = "role-${each.key}"
  slug = "role-${each.key}"
}

resource "netbox_cluster_type" "libvirt" {
  name = "libvirt"
  slug = "libvirt"
}

resource "netbox_cluster" "notebook" {
  name            = "notebook"
  cluster_type_id = netbox_cluster_type.libvirt.id
  description     = "libvirt/KVM local (qemu:///system)"
  tags            = [netbox_tag.opentofu.name]
}

resource "netbox_prefix" "lab" {
  prefix      = local.network_cidr
  status      = "active"
  description = "Rede ${libvirt_network.lab.name} (NAT do libvirt)"
  tags        = [netbox_tag.opentofu.name]
}

resource "netbox_virtual_machine" "vm" {
  for_each = local.vms

  name         = module.vm[each.key].name
  cluster_id   = netbox_cluster.notebook.id
  status       = "active"
  vcpus        = each.value.vcpu
  memory_mb    = each.value.memory_mib
  disk_size_mb = each.value.disk_gib * 1024
  tags         = [netbox_tag.opentofu.name, netbox_tag.role[each.value.role].name]
}

resource "netbox_interface" "vm" {
  for_each = local.vms

  name               = local.interface_name
  virtual_machine_id = netbox_virtual_machine.vm[each.key].id
  tags               = [netbox_tag.opentofu.name]
}

resource "netbox_mac_address" "vm" {
  for_each = local.vms

  mac_address                  = upper(local.macs[each.key])
  virtual_machine_interface_id = netbox_interface.vm[each.key].id
  tags                         = [netbox_tag.opentofu.name]
}

resource "netbox_ip_address" "vm" {
  for_each = local.vms

  ip_address                   = "${each.value.ip}/${split("/", netbox_prefix.lab.prefix)[1]}"
  status                       = "active"
  dns_name                     = each.key
  virtual_machine_interface_id = netbox_interface.vm[each.key].id
  tags                         = [netbox_tag.opentofu.name]
}

resource "netbox_primary_ip" "vm" {
  for_each = local.vms

  virtual_machine_id = netbox_virtual_machine.vm[each.key].id
  ip_address_id      = netbox_ip_address.vm[each.key].id
}
