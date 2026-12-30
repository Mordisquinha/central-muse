#!/bin/zsh
# Prova que o app ABERTO tem janela na tela: abre, fecha, clica no Dock, minimiza, sai e abre de novo.
# Uso: ./provar-abertura.sh [pasta do app]. Usa uma cópia do app montado, com outra identidade, conta de teste e janela quase invisível. Não toca no app do dono.
cd "${0:A:h}"
id=ai.letsjoin.centralmuse.abertura$$; T=$(mktemp -d /private/tmp/muse-abertura.XXXXXX); app=$T/Prova.app; cmd=$T/cmd; falhas=0
pid() { pgrep -f "^$app/Contents/MacOS/CentralMuse"; }
trap 'p=$(pid); [ -n "$p" ] && kill $p; sleep 1; defaults delete $id 2>/dev/null; rm -rf $T ~/Library/Preferences/$id.plist' EXIT
clang -dynamiclib -fobjc-arc -framework AppKit controle.m -o $T/controle.dylib && codesign -f -s - $T/controle.dylib 2>/dev/null
cat > $T/janela.swift <<'E'
import AppKit
// Só conta janela visível, com alfa maior que zero e dentro de um monitor de verdade.
let pid = Int32(CommandLine.arguments[1])!
let topo = NSScreen.screens[0].frame.maxY
for w in CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as! [[String: Any]] where (w["kCGWindowOwnerPID"] as? Int32) == pid && (w["kCGWindowLayer"] as? Int) == 0 && (w["kCGWindowAlpha"] as? Double ?? 0) > 0 {
    let r = CGRect(dictionaryRepresentation: w["kCGWindowBounds"] as! CFDictionary)!
    if NSScreen.screens.contains(where: { $0.frame.intersects(CGRect(x: r.minX, y: topo - r.maxY, width: r.width, height: r.height)) }) { print("\(Int(r.width))x\(Int(r.height))") }
}
E
swiftc $T/janela.swift -o $T/janela
cp -R "${1:-../entrega}/Central Muse.app" $app; P=$app/Contents/Info.plist
plutil -replace CFBundleIdentifier -string $id $P; plutil -replace CFBundleName -string "Prova" $P; plutil -replace CFBundleDisplayName -string "Prova" $P
plutil -insert LSEnvironment -json "{\"MUSE_CMD\":\"$cmd\",\"CFFIXED_USER_HOME\":\"$T/casa\",\"DYLD_INSERT_LIBRARIES\":\"$T/controle.dylib\"}" $P
codesign --force --sign - $app 2>/dev/null
mkdir -p "$T/casa/Library/Application Support/Central Muse"
# A conta é essencial: é ela que cria os bastidores, e sem eles o defeito antigo não aparece.
echo "[{\"id\":\"$(uuidgen)\",\"nome\":\"Teste\",\"cor\":\"azul\",\"pausada\":false}]" > "$T/casa/Library/Application Support/Central Muse/contas.json"
janela() { p=$(pid); [ -n "$p" ] && $T/janela $p; }
prova() { [[ "$2" = ${~3} ]] && echo "OK     $1 ($2)" || { echo "FALHOU $1: '${2:-sem janela}'"; falhas=$((falhas+1)); }; }
esperar() { for i in {1..12}; do [ -n "$(janela)" ] && { sleep 1.2; break; }; sleep 0.4; done; janela; }
mandar() { echo $1 > $cmd; for i in {1..25}; do [ -e $cmd ] || break; sleep 0.1; done; sleep ${2:-1}; }
sair() { mandar sair 0.2; for i in {1..25}; do pid >/dev/null || return; sleep 0.2; done; echo "FALHOU sair"; falhas=$((falhas+1)); }
open -g $app; prova "abre com janela" "$(esperar)" "*x*"
mandar mover; mandar fechar; prova "fechar tira a janela e o app continua" "$(janela)$(pid >/dev/null && echo vivo)" "vivo"
open -g $app; prova "clique no Dock traz a janela fechada" "$(esperar)" "1000x700"
mandar minimizar 1.5; open -g $app; prova "clique no Dock traz a janela minimizada" "$(esperar)" "1000x700"
mandar fechar; sair; open -g $app; prova "sair sem janela e abrir de novo mostra a janela, no mesmo tamanho" "$(esperar)" "1000x700"
sair; echo "$((5-falhas)) de 5 provas de abertura passaram"; exit $falhas
