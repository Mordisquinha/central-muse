#!/bin/bash
# Instala ou atualiza o Central Muse no Mac. O repositório é privado, então usa o GitHub CLI já logado.
# CENTRAL_MUSE_PASTA muda o destino; CENTRAL_MUSE_NAO_ABRIR=1 só instala. Não usa sudo.
set -euo pipefail
REPO="Mordisquinha/central-muse"
parar() { echo "Não instalei: $1" >&2; exit 1; }

principal() {
  [[ "$(uname -s)" == Darwin ]] || parar "este instalador é para Mac."
  [[ "$(sysctl -n hw.optional.arm64 2>/dev/null || true)" == 1 ]] || parar "precisa de um Mac com chip da Apple."
  local sistema; sistema="$(sw_vers -productVersion)"
  (( ${sistema%%.*} >= 26 )) || parar "precisa do macOS 26. Este é o $sistema."
  command -v gh >/dev/null || parar "instale o GitHub CLI (https://cli.github.com) e rode: gh auth login"
  gh auth status >/dev/null 2>&1 || parar "rode antes: gh auth login"

  local pasta="${CENTRAL_MUSE_PASTA:-/Applications}"
  [[ -d "$pasta" && -w "$pasta" ]] || parar "não posso escrever em $pasta."
  local app="$pasta/Central Muse.app" tag resumo
  read -r tag resumo <<< "$(gh api "repos/$REPO/releases/latest" --jq '[.tag_name, (.assets[] | select(.name=="Central-Muse-Mac.zip") | .digest)] | join(" ")')" || parar "sua conta não vê o repositório."
  [[ -n "$tag" && "$resumo" =~ ^sha256:[0-9a-f]{64}$ ]] || parar "não achei a versão publicada."

  TEMP="$(mktemp -d)"; trap 'rm -rf "$TEMP"' EXIT
  echo "Baixando o Central Muse ${tag#v}…"
  gh release download "$tag" -R "$REPO" -p Central-Muse-Mac.zip -D "$TEMP" || parar "o download falhou."
  [[ "sha256:$(shasum -a 256 "$TEMP/Central-Muse-Mac.zip" | cut -d' ' -f1)" == "$resumo" ]] || parar "o arquivo chegou diferente do publicado."
  ditto -x -k "$TEMP/Central-Muse-Mac.zip" "$TEMP/aberto" || parar "o pacote está danificado."
  local novo="$TEMP/aberto/Central Muse.app"
  codesign --verify --strict "$novo" || parar "o pacote está alterado."
  [[ "$(plutil -extract CFBundleIdentifier raw "$novo/Contents/Info.plist")" == ai.letsjoin.centralmuse ]] || parar "o pacote não é o Central Muse."

  # Fecha só a cópia desta pasta.
  if pkill -TERM -f "^$app/Contents/MacOS/CentralMuse"; then sleep 2; fi
  rm -rf "$app.anterior"; [[ -e "$app" ]] && mv "$app" "$app.anterior"
  if ! mv "$novo" "$app"; then [[ -e "$app.anterior" ]] && mv "$app.anterior" "$app"; parar "não consegui pôr o app em $pasta."; fi
  rm -rf "$app.anterior"
  echo "Pronto: Central Muse ${tag#v} em $app"
  [[ -n "${CENTRAL_MUSE_NAO_ABRIR:-}" ]] || open "$app"
}
principal
