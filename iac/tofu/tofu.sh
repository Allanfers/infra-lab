#!/usr/bin/env bash
# tofu com os segredos do sops no ambiente (só em memória, nada gravado em disco):
#   secrets/tofu.env    -> TF_VAR_state_passphrase (cifra o state e os planos)
#   secrets/netbox.yaml -> NETBOX_SERVER_URL e NETBOX_API_TOKEN (provider do NetBox)
# Uso: iac/tofu/tofu.sh <ambiente> <comando do tofu...>   ex.: iac/tofu/tofu.sh dev plan
set -euo pipefail
raiz=$(cd "$(dirname "$0")/../.." && pwd)
amb=${1:?uso: tofu.sh <ambiente> <comando do tofu...>}; shift
cd "$raiz/iac/tofu/envs/$amb"

tofu_cmd=$(printf '%q ' tofu "$@")
interno="sops exec-env $(printf %q "$raiz/secrets/tofu.env") $(printf %q "$tofu_cmd")"
exec sops exec-env "$raiz/secrets/netbox.yaml" \
  "NETBOX_SERVER_URL=\"\$netbox_url\" NETBOX_API_TOKEN=\"\$netbox_api_token\" $interno"
