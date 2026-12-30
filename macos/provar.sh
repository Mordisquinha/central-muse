#!/bin/zsh
# Compila e roda as provas do Mac, sem abrir janela. Uso: ./provar.sh [--fotos]
set -e
cd "${0:A:h}"
swift build --product Provas 2>&1 | grep -E "error|warning:" || true
fotos=../.ferramentas/fotos; mkdir -p $fotos
porta=$((20000 + RANDOM % 20000))
python3 -I -m http.server $porta --bind 127.0.0.1 --directory ../ensaio >/dev/null 2>&1 &
servidor=$!; trap "kill $servidor" EXIT
sleep 0.7
"$(swift build --show-bin-path)/Provas" http://127.0.0.1:$porta/ $fotos "$@"
