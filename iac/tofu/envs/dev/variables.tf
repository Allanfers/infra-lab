variable "state_passphrase" {
  description = "Senha que cifra o state e os planos. Vem de secrets/tofu.env (TF_VAR_state_passphrase)."
  type        = string
  sensitive   = true

  validation {
    condition     = length(var.state_passphrase) >= 16
    error_message = "A senha do state precisa de pelo menos 16 caracteres."
  }
}

variable "base_image_file" {
  description = "Imagem cloud do Ubuntu já verificada (gerada por targets/vm-images/ubuntu-24.04.sh)."
  type        = string
  default     = "~/.cache/infra-lab/images/ubuntu-24.04-20261017.img"
}

variable "ssh_public_key_file" {
  description = "Chave pública do lab, autorizada nas VMs."
  type        = string
  default     = "~/.ssh/lab_ed25519.pub"
}
