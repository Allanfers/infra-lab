# Conceitos: fase avançada (Kubernetes e GitOps)

> Leitura de conceitos apenas. Instalação e provisionamento serão discutidos depois, quando as fases 1 (containers) e 2 (VMs) estiverem dominadas.
>
> Pré-requisito mental: entender bem Docker e Compose. Quase todo conceito do Kubernetes é "o que o Compose faz, só que distribuído e autorregulado".

---

## 1. O problema que o Kubernetes resolve

Com Docker Compose, numa máquina só:
- Se o container morre, ele até pode reiniciar (`restart: always`), mas **se a máquina cai, tudo cai**.
- Para rodar em 3 máquinas, você copia o compose para cada uma e coordena à mão.
- Para atualizar sem parar o serviço (*rolling update*), você faz à mão.
- Para distribuir tráfego entre réplicas, você configura um proxy à mão.

O **Kubernetes (K8s)** é um **orquestrador**: você declara *"quero 3 réplicas desta aplicação, acessíveis nesta porta"* e ele mantém isso verdadeiro continuamente, em várias máquinas, recriando o que falhar.

### O conceito-chave: loop de reconciliação
```
   estado desejado (o que você declarou)
              │
              ▼
   ┌─────► comparar ◄──── estado atual (o que existe de fato)
   │          │
   │          ▼ diferença?
   │       agir (criar, remover, reiniciar)
   └──────────┘   (repete para sempre)
```
É a mesma ideia do `tofu plan/apply`, só que **rodando sem parar** e sem você pedir. Esse conceito também é a base do GitOps.

---

## 2. Arquitetura

```
┌──────────────── CONTROL PLANE (o "cérebro") ────────────────┐
│ kube-apiserver   → porta de entrada; tudo passa por ele      │
│ etcd             → banco chave-valor com o estado do cluster │
│ scheduler        → decide em qual nó cada Pod vai rodar      │
│ controller-mgr   → os loops de reconciliação                 │
└──────────────────────────┬───────────────────────────────────┘
                           │
      ┌────────────────────┼────────────────────┐
┌─────┴──── NÓ 1 ───┐ ┌────┴───── NÓ 2 ───┐ ┌──┴─────── NÓ 3 ───┐
│ kubelet           │ │ kubelet           │ │ kubelet           │  ← agente que executa os Pods
│ container runtime │ │ container runtime │ │ container runtime │  ← containerd (executa containers)
│ kube-proxy        │ │ kube-proxy        │ │ kube-proxy        │  ← regras de rede dos Services
└───────────────────┘ └───────────────────┘ └───────────────────┘
```

No lab, o control plane e os nós podem ser **a mesma máquina** (cluster de um nó) ou **VMs do libvirt** (cluster multinó, mais realista).

---

## 3. Objetos principais (e o equivalente no Compose)

| Objeto | O que é | Equivalente no Compose |
|---|---|---|
| **Pod** | Menor unidade: 1+ containers que compartilham rede e disco | Um `service` com uma réplica |
| **Deployment** | Mantém N réplicas de um Pod; faz rolling update e rollback | `deploy.replicas` (bem mais limitado) |
| **Service** | Endereço estável e balanceamento para um grupo de Pods | Nome DNS do serviço na rede do Compose |
| **Ingress / Gateway API** | Entrada HTTP externa com regras por domínio/caminho | Um Nginx/Traefik que você configura à mão |
| **ConfigMap** | Configuração injetada (variáveis, arquivos) | `environment:` / arquivos montados |
| **Secret** | Igual ao ConfigMap, para dados sensíveis (base64, *não* criptografado por padrão!) | `secrets:` |
| **Namespace** | Separação lógica (ex.: `observability`, `apps`) | Projetos Compose diferentes |
| **PersistentVolume / PVC** | Disco que sobrevive ao Pod | `volumes:` |
| **StatefulSet** | Para aplicações com identidade e disco fixos (bancos) | — |
| **DaemonSet** | Um Pod em **cada** nó (ex.: coletor de logs) | — |

Tudo é declarado em **YAML** (*manifests*) e enviado com `kubectl apply -f`.

---

## 4. Distribuições locais

| | O que é | Prós | Contras |
|---|---|---|---|
| **k3s** | Kubernetes certificado e mínimo (Rancher/SUSE), binário único | Leve (~500 MB), perto de produção, roda em VM ou bare metal | Instala no host ou em VM (sujeira se for no host) |
| **k3d** | k3s rodando **dentro de containers Docker** | Cria e destrói clusters em segundos, multinó fácil | Uma camada a mais (Docker dentro do Docker) |
| **kind** | "Kubernetes in Docker", projeto oficial do K8s | Ótimo para testar e para CI | Pensado para testes, não para uso prolongado |
| minikube | O clássico para estudo | Muitos *addons* prontos | Mais pesado; abstrai demais |
| MicroK8s | Distribuição da Canonical | Simples | Instala via **snap** (bloqueado no Mint) |
| Talos Linux | SO imutável feito só para Kubernetes | Moderno, seguro, 100% via API | Exige VMs dedicadas; curva maior |

**Recomendação provisória**: **k3s em VMs do libvirt**, criadas pelo OpenTofu e configuradas pelo Ansible. Isso reaproveita tudo das fases 1 e 2. Para testes rápidos e CI, **k3d**. (Decidimos de vez quando chegar a hora.)

---

## 5. Ferramentas

### kubectl
- **O que é**: a CLI oficial; conversa com o `kube-apiserver`.
- **Conceitos**: `kubeconfig` (arquivo `~/.kube/config` com clusters, usuários e *contexts*); *context* = qual cluster/namespace você está usando agora.
- Comandos-base: `get`, `describe`, `apply -f`, `logs`, `exec`, `port-forward`.
- **Alternativas/complementos**: `kubectx`/`kubens` (trocar de contexto e namespace rápido).

### Helm
- **O que é**: gerenciador de pacotes do Kubernetes. Um **chart** é um pacote de manifests com **templates**; você ajusta via `values.yaml`; cada instalação vira um **release** com histórico (permite rollback).
- **Analogia**: `apt install`, só que para aplicações no cluster.
- **Alternativas**: **Kustomize** (embutido no kubectl; sem templates, aplica "camadas" de modificações sobre YAML puro, mais simples e explícito), **Timoni**/**CUE** (configuração tipada), manifests puros.
- Na prática, o mercado usa os dois: Helm para instalar softwares de terceiros, Kustomize para os seus.

### k9s
- **O que é**: interface de terminal (TUI) para navegar no cluster: ver Pods, logs, entrar em containers, deletar recursos, tudo com atalhos.
- **Alternativas**: **Lens** e **Headlamp** (interfaces gráficas), **Kubernetes Dashboard**.
- Dica: aprenda primeiro o `kubectl` puro; o k9s acelera depois.

---

## 6. GitOps e ArgoCD

### O que é GitOps
Um modelo de operação com 4 princípios (definidos pelo OpenGitOps/CNCF):
1. **Declarativo**: o sistema é descrito pelo estado desejado.
2. **Versionado e imutável**: esse estado vive no **git** (histórico, revisão, rollback com `git revert`).
3. **Puxado automaticamente**: um agente *dentro* do cluster **busca** as mudanças no git (*pull*), em vez de o CI *empurrar* com `kubectl apply` (*push*).
4. **Reconciliado continuamente**: o agente corrige qualquer diferença (drift) entre o git e o cluster.

```
Push (CI tradicional):   git → CI → kubectl apply → cluster      (o CI precisa de credenciais do cluster)
Pull (GitOps):           git ← agente no cluster → aplica         (as credenciais ficam dentro do cluster)
```

Vantagens: o git vira a fonte de verdade; mudanças manuais são desfeitas automaticamente; auditoria grátis (`git log`); o cluster não precisa ficar exposto para o CI.

### ArgoCD
- **O que é**: ferramenta de GitOps (projeto graduado da CNCF) que roda no cluster, observa repositórios git e sincroniza. Tem **interface web** que mostra cada aplicação, seu estado (*Synced*, *OutOfSync*, *Healthy*) e as diferenças.
- **Conceitos**: `Application` (o vínculo "este caminho do git → este namespace"), *sync* (manual ou automático), *self-heal* (desfaz mudanças manuais), *App of Apps* (uma aplicação que gerencia outras).
- **Alternativas**:
  | Ferramenta | Diferença |
  |---|---|
  | **Flux CD** | Também graduado na CNCF; mais "nativo Kubernetes" e modular, sem interface web própria |
  | Rancher Fleet | Foco em gerenciar muitos clusters |
  | Jenkins X | GitOps + CI integrados; menos usado hoje |
- **Por que ArgoCD**: a interface visual ajuda muito a *entender* o que está acontecendo, e é o mais adotado no mercado.

---

## 7. Como isso se conecta ao resto do lab

```
OpenTofu ──► cria VMs ──► Ansible instala k3s ──► registra no NetBox
                                    │
                                    ▼
                       ArgoCD (dentro do cluster)
                                    │ observa
                                    ▼
                      infra-lab/platform/k8s/  (git)
```
- **OpenTofu + Ansible** continuam cuidando da **infraestrutura** (as máquinas).
- **ArgoCD** passa a cuidar do que roda **dentro** do cluster.
- O **inventário** passa a registrar também clusters e namespaces.

## 8. Quando vale a pena (e quando não)

Vale quando você quiser praticar: alta disponibilidade, rolling updates, autoescala, GitOps, ou quando a observabilidade/IA precisarem de uma plataforma "de verdade".

**Não vale** para rodar o plano de controle do lab (NetBox, MySQL): o Compose continua mais simples para isso. Custo estimado: cluster k3s com 3 VMs ≈ 3–4,5 GB de RAM.

---

### ❓ Dúvidas
<!-- escreva aqui -->
