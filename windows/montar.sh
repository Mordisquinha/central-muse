#!/usr/bin/env bash
# Compila o app e o instalador do Windows em windows/saida. Roda no Mac, no Linux e no Git Bash do Windows.
# Precisa do .NET 10 SDK e do NSIS 3 (no Mac: brew install dotnet-sdk makensis). Uso: ./montar.sh [versão] [origem de prova] [pasta]
set -euo pipefail
cd "$(dirname "$0")"
# Sem isto o NSIS não lê acentos fora do Windows.
export LC_ALL=en_US.UTF-8
versao=${1:-1.1}; origem=${2:-}; saida=${3:-saida}
mkdir -p "$saida"; saida=$(cd "$saida" && pwd)
rm -rf "$saida/app"
dotnet publish CentralMuse/CentralMuse.csproj -c Release -o "$saida/app" --artifacts-path "$saida/obra" -p:Version="$versao" ${origem:+-p:Origem="$origem"} -v q --nologo
rm -f "$saida"/app/*.xml "$saida"/app/*.pdb "$saida"/app/createdump.exe
wv="$saida/MicrosoftEdgeWebview2Setup.exe"
[ -s "$wv" ] || curl -fsSL --proto '=https' --proto-redir '=https' -o "$wv" 'https://go.microsoft.com/fwlink/p/?LinkId=2124703'
grep -aq 'Microsoft Corporation' "$wv" && head -c 2 "$wv" | grep -q MZ || { echo "O instalador do WebView2 não parece ser o da Microsoft."; rm -f "$wv"; exit 1; }
v4=$versao; while [ "$(tr -cd . <<<"$v4" | wc -c)" -lt 3 ]; do v4=$v4.0; done
nsis=$(command -v makensis || ls "/c/Program Files (x86)/NSIS/makensis.exe" 2>/dev/null) || { echo "Falta o NSIS 3."; exit 1; }
# No Git Bash, o NSIS precisa de caminho do Windows e de opções com traço.
if command -v cygpath >/dev/null; then base=$(cygpath -w "$saida"); b='\'; else base=$saida; b=/; fi
"$nsis" -V2 -WX -INPUTCHARSET UTF8 "-DVERSAO=$versao" "-DVERSAO4=$v4" "-DARQUIVOS=$base${b}app${b}*" "-DWEBVIEW2=$base${b}${wv##*/}" "-DSAIDA=$base${b}Central-Muse-Windows.exe" instalador.nsi
ls -l "$saida/Central-Muse-Windows.exe"
(command -v sha256sum >/dev/null && sha256sum "$saida/Central-Muse-Windows.exe" || shasum -a 256 "$saida/Central-Muse-Windows.exe") | cut -c1-64
