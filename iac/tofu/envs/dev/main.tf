locals {
  network_cidr = "10.10.10.0/24"
  gateway      = cidrhost(local.network_cidr, 1)

  # IP fixo por VM. O MAC é derivado do IP (10.10.10.11 -> 52:54:00:0a:0a:0b) e a
  # reserva de DHCP da rede entrega sempre o mesmo IP para aquele MAC.
  vms = {
    app01 = { ip = cidrhost(local.network_cidr, 11), role = "app", vcpu = 1, memory_mib = 1024, disk_gib = 10 }
    db01  = { ip = cidrhost(local.network_cidr, 12), role = "db", vcpu = 1, memory_mib = 1024, disk_gib = 10 }
    mcp01 = { ip = cidrhost(local.network_cidr, 13), role = "mcp", vcpu = 1, memory_mib = 1024, disk_gib = 10 }
  }

  macs = {
    for name, vm in local.vms :
    name => format("52:54:00:%02x:%02x:%02x", [for o in slice(split(".", vm.ip), 1, 4) : tonumber(o)]...)
  }
}

# Rede própria do lab: NAT para a internet, isolada da sua rede local.
resource "libvirt_network" "lab" {
  name      = "lab-dev"
  autostart = true

  forward = { mode = "nat" }

  ips = [
    {
      address = local.gateway
      prefix  = tonumber(split("/", local.network_cidr)[1])
      dhcp = {
        # faixa dinâmica separada dos IPs fixos (.11 em diante)
        ranges = [{ start = cidrhost(local.network_cidr, 100), end = cidrhost(local.network_cidr, 199) }]
        hosts  = [for name, vm in local.vms : { name = name, mac = local.macs[name], ip = vm.ip }]
      }
    },
  ]
}

# Imagem base, enviada do arquivo local verificado.
resource "libvirt_volume" "ubuntu_base" {
  name = "ubuntu-24.04-20261017.qcow2"
  pool = "default"

  target = {
    format = { type = "qcow2" }
  }

  create = {
    content = { url = pathexpand(var.base_image_file) }
  }

  lifecycle {
    precondition {
      condition     = fileexists(pathexpand(var.base_image_file))
      error_message = "Imagem base não encontrada. Rode: targets/vm-images/ubuntu-24.04.sh"
    }
  }
}

module "vm" {
  source   = "../../modules/vm"
  for_each = local.vms

  name             = each.key
  vcpu             = each.value.vcpu
  memory_mib       = each.value.memory_mib
  disk_gib         = each.value.disk_gib
  base_volume_path = libvirt_volume.ubuntu_base.path
  network_name     = libvirt_network.lab.name
  mac              = local.macs[each.key]
  ssh_public_key   = file("${path.root}/../../chaves/lab_ed25519.pub") # pública: versionada; a privada fica em ~/.ssh
}
