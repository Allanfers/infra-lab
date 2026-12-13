# infra-lab

Laboratório pessoal de infraestrutura automatizável: inventário (NetBox + MySQL), VMs com libvirt/KVM criadas pelo OpenTofu, configuração com Ansible e CI.

- Plano e registro de execução: [`docs/04-plano-implantacao.md`](docs/04-plano-implantacao.md)
- Conceitos: [`docs/01-fundamentos.md`](docs/01-fundamentos.md)
- Regras de operação: [`docs/manuais/`](docs/manuais/)

## Estrutura

| Pasta | Conteúdo |
|---|---|
| `inventory/` | NetBox (`netbox/`) e MySQL com schema próprio (`custom-db/`) |
| `iac/tofu/` | Módulos e ambientes do OpenTofu |
| `iac/ansible/` | Inventários, roles e playbooks |
| `targets/` | Apps e imagens de VM |
| `secrets/` | Segredos **criptografados** com sops + age |
| `platform/` | Observabilidade e Kubernetes (fases futuras) |
| `docs/` | Documentação, manuais e ADRs |
