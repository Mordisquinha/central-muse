#!/bin/zsh
# Compila e monta "Central Muse.app" em ../entrega, ou na pasta indicada. Não abre nada. Uso: ./montar.sh [pasta]
set -e
cd "${0:A:h}"
swift build -c release --product CentralMuse
app="${1:-../entrega}/Central Muse.app"; tmp=$(mktemp -d)
versao=${VERSAO:-1.1}
# Trocar o app com ele aberto pode tirar dele o microfone e a câmera até reiniciar.
pgrep -f "^${app:a}/Contents/MacOS/" >/dev/null && { echo "Feche o Central Muse antes de montar."; exit 1; }
rm -rf "$app"; mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$tmp/i.iconset"
cp "$(swift build -c release --show-bin-path)/CentralMuse" "$app/Contents/MacOS/CentralMuse"
cp ../compartilhado/ponte.js "$app/Contents/Resources/"
swift icone.swift "$tmp/i.png"
for t in 16 32 128 256 512; do
  sips -z $t $t "$tmp/i.png" --out "$tmp/i.iconset/icon_${t}x$t.png" >/dev/null
  sips -z $((t*2)) $((t*2)) "$tmp/i.png" --out "$tmp/i.iconset/icon_${t}x$t@2x.png" >/dev/null
done
iconutil -c icns "$tmp/i.iconset" -o "$app/Contents/Resources/AppIcon.icns"
cat > "$app/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>CentralMuse</string>
  <key>CFBundleIdentifier</key><string>ai.letsjoin.centralmuse</string>
  <key>CFBundleName</key><string>Central Muse</string>
  <key>CFBundleDisplayName</key><string>Central Muse</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>VERSAO</string>
  <key>CFBundleVersion</key><string>VERSAO</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleDevelopmentRegion</key><string>pt-BR</string>
  <key>CFBundleLocalizations</key><array><string>pt-BR</string></array>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSMicrophoneUsageDescription</key><string>A página do Muse usa o microfone quando você fala com um agente.</string>
  <key>NSCameraUsageDescription</key><string>A página do Muse usa a câmera quando você envia uma foto a um agente.</string>
</dict></plist>
P
sed -i '' "s#<string>VERSAO</string>#<string>$versao</string>#" "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict "$app" && plutil -lint -s "$app/Contents/Info.plist"
echo "$app pronto"
