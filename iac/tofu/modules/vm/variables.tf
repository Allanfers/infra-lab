variable "name" {
  description = "Nome da VM: domínio no libvirt e hostname."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{0,62}$", var.name))
    error_message = "Use letras minúsculas, números e hífen (rótulo DNS, até 63 caracteres)."
  }
}

variable "vcpu" {
  description = "Número de vCPUs."
  type        = number
  default     = 1
}

variable "memory_mib" {
  description = "Memória em MiB."
  type        = number
  default     = 1024
}

variable "disk_gib" {
  description = "Tamanho do disco em GiB (o cloud-init cresce a partição até ele)."
  type        = number
  default     = 10
}

variable "pool" {
  description = "Pool do libvirt onde ficam os discos."
  type        = string
  default     = "default"
}

variable "base_volume_path" {
  description = "Caminho do volume da imagem base (backing file do disco)."
  type        = string
}

variable "network_name" {
  description = "Rede do libvirt onde a VM é conectada."
  type        = string
}

variable "mac" {
  description = "MAC fixo da placa de rede: a reserva de DHCP da rede associa este MAC ao IP da VM."
  type        = string

  validation {
    condition     = can(regex("^52:54:00(:[0-9a-f]{2}){3}$", var.mac))
    error_message = "Use o prefixo do QEMU/KVM: 52:54:00:xx:xx:xx (minúsculas)."
  }
}

variable "ssh_public_key" {
  description = "Chave pública SSH autorizada para o usuário ubuntu."
  type        = string
}
