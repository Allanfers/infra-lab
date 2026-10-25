terraform {
  required_version = ">= 1.13.0"

  required_providers {
    libvirt = {
      source  = "dmacvicar/libvirt"
      version = "0.9.9"
    }
  }

  # State e planos cifrados (recurso do OpenTofu). A senha vem de secrets/tofu.env
  # via iac/tofu/tofu.sh; sem ela, o tofu se recusa a ler ou gravar o state.
  encryption {
    key_provider "pbkdf2" "senha" {
      passphrase = var.state_passphrase
    }
    method "aes_gcm" "padrao" {
      keys = key_provider.pbkdf2.senha
    }
    state {
      method   = method.aes_gcm.padrao
      enforced = true
    }
    plan {
      method   = method.aes_gcm.padrao
      enforced = true
    }
  }
}

provider "libvirt" {
  uri = "qemu:///system"
}
