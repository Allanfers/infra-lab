locals {
  user_data = templatefile("${path.module}/templates/user-data.yaml.tftpl", {
    hostname       = var.name
    ssh_public_key = trimspace(var.ssh_public_key)
  })
  meta_data = yamlencode({
    instance-id    = var.name
    local-hostname = var.name
  })
}

# Impressão digital do cloud-init, guardada no state. O ISO do libvirt_cloudinit_disk vive em
# /tmp e some quando o notebook reinicia; usá-lo como gatilho recriava as VMs a cada reboot.
# Este hash só muda quando o conteúdo do cloud-init muda.
resource "terraform_data" "cloudinit" {
  input = sha256(join("\n---\n", [local.user_data, local.meta_data]))
}

# Disco da VM: qcow2 sobre a imagem base (guarda só as diferenças).
resource "libvirt_volume" "disk" {
  name     = "${var.name}.qcow2"
  pool     = var.pool
  capacity = var.disk_gib * 1024 * 1024 * 1024

  target = {
    format = { type = "qcow2" }
  }

  backing_store = {
    path   = var.base_volume_path
    format = { type = "qcow2" }
  }

  # O cloud-init só roda no primeiro boot: mudou a configuração, a VM nasce de novo.
  lifecycle {
    replace_triggered_by = [terraform_data.cloudinit]
  }
}

# ISO "cidata" com user-data e meta-data (fonte de dados NoCloud).
resource "libvirt_cloudinit_disk" "seed" {
  name      = "${var.name}-cloudinit"
  user_data = local.user_data
  meta_data = local.meta_data
}

resource "libvirt_volume" "seed" {
  name = "${var.name}-cloudinit.iso"
  pool = var.pool

  create = {
    content = { url = libvirt_cloudinit_disk.seed.path }
  }

  # O caminho do ISO muda quando ele é regerado em /tmp; o conteúdo é vigiado pelo hash.
  lifecycle {
    ignore_changes       = [create]
    replace_triggered_by = [terraform_data.cloudinit]
  }
}

resource "libvirt_domain" "vm" {
  name        = var.name
  type        = "kvm"
  vcpu        = var.vcpu
  memory      = var.memory_mib
  memory_unit = "MiB"
  running     = true
  autostart   = false # como os containers: o lab só sobe quando você quer

  os = {
    type         = "hvm"
    type_arch    = "x86_64"
    type_machine = "q35"
  }

  devices = {
    # Discos pelo caminho do arquivo (type='file'), não por pool/volume: no Ubuntu, o
    # virt-aa-helper (perfil AppArmor da VM) não segue o backing file de discos type='volume'
    # e o QEMU leva "Permission denied" ao abrir a imagem base.
    disks = [
      {
        source = { file = { file = libvirt_volume.disk.path } }
        target = { dev = "vda", bus = "virtio" }
        driver = { type = "qcow2" }
      },
      {
        device = "cdrom"
        source = { file = { file = libvirt_volume.seed.path } }
        target = { dev = "sda", bus = "sata" }
      },
    ]

    interfaces = [
      {
        type   = "network"
        model  = { type = "virtio" }
        mac    = { address = var.mac }
        source = { network = { network = var.network_name } }
      },
    ]

    graphics = [
      { vnc = { auto_port = true, listen = "127.0.0.1" } },
    ]
  }

  lifecycle {
    replace_triggered_by = [terraform_data.cloudinit]
  }
}
