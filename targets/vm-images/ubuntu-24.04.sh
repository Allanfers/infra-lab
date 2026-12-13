#!/usr/bin/env bash
# Baixa e verifica a imagem cloud do Ubuntu 24.04 usada como base das VMs.
# Verificação dupla: assinatura GPG da Canonical sobre o SHA256SUMS + SHA256 fixado aqui.
# Atualizar: trocar RELEASE e SHA256 (do SHA256SUMS assinado do novo release) e rodar de novo.
set -euo pipefail

RELEASE=20261017
SHA256=04e8f2461a16a44e78a370284471f29616cdd9baf1893df25807b71f985b6c94
ARQUIVO=ubuntu-24.04-server-cloudimg-amd64.img
CHAVE=D2EB44626FDDC30B513D5BB71A5D6C4C7DB87C81   # UEC Image Automatic Signing Key <cdimage@ubuntu.com>
URL=https://cloud-images.ubuntu.com/releases/noble/release-$RELEASE

destino=${IMAGES_DIR:-$HOME/.cache/infra-lab/images}
final="$destino/ubuntu-24.04-$RELEASE.img"
mkdir -p "$destino"

if [ -f "$final" ] && echo "$SHA256  $final" | sha256sum -c --quiet 2>/dev/null; then
  echo "ok  $final (já existe e confere)"; exit 0
fi

tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
export GNUPGHOME="$tmp/gnupg"; mkdir -m 700 "$GNUPGHOME"
curl -fsSL "https://keyserver.ubuntu.com/pks/lookup?op=get&search=0x$CHAVE" | gpg -q --import
curl -fsSL -o "$tmp/SHA256SUMS" "$URL/SHA256SUMS" -o "$tmp/SHA256SUMS.gpg" "$URL/SHA256SUMS.gpg"
gpg -q --status-fd 1 --verify "$tmp/SHA256SUMS.gpg" "$tmp/SHA256SUMS" 2>/dev/null | grep -q "VALIDSIG $CHAVE" \
  || { echo "ERRO: assinatura do SHA256SUMS inválida" >&2; exit 1; }
grep -q "^$SHA256 \*$ARQUIVO$" "$tmp/SHA256SUMS" \
  || { echo "ERRO: o SHA256 fixado não está no SHA256SUMS assinado" >&2; exit 1; }

curl -fL --progress-bar -o "$tmp/$ARQUIVO" "$URL/$ARQUIVO"
echo "$SHA256  $tmp/$ARQUIVO" | sha256sum -c --quiet
mv "$tmp/$ARQUIVO" "$final"
echo "ok  $final"
