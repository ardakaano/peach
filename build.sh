#!/bin/zsh
# Peach — tek komutla derleme: web arayüzü + Swift uygulaması + .app paketi
set -euo pipefail
cd "$(dirname "$0")"

APP="Peach.app"

if ! command -v node >/dev/null 2>&1; then
  echo "✗ Node.js bulunamadı. Önce Node.js kur: https://nodejs.org"
  exit 1
fi

if [ ! -d app/node_modules ]; then
  echo "→ Bağımlılıklar kuruluyor (npm install)…"
  (cd app && npm install --no-audit --no-fund)
fi

echo "→ 1/4 Web arayüzü derleniyor (esbuild)…"
(cd app && node build.mjs)

if [ ! -f native/AppIcon.icns ] || [ "${FORCE_ICON:-0}" = "1" ]; then
  echo "→ 2/4 Uygulama simgesi üretiliyor…"
  (cd native && swift make_icon.swift icon_1024.png)
  rm -rf native/AppIcon.iconset && mkdir native/AppIcon.iconset
  local dir="native/AppIcon.iconset"
  sips -z 16 16 native/icon_1024.png --out "$dir/icon_16x16.png" >/dev/null
  sips -z 32 32 native/icon_1024.png --out "$dir/icon_16x16@2x.png" >/dev/null
  sips -z 32 32 native/icon_1024.png --out "$dir/icon_32x32.png" >/dev/null
  sips -z 64 64 native/icon_1024.png --out "$dir/icon_32x32@2x.png" >/dev/null
  sips -z 128 128 native/icon_1024.png --out "$dir/icon_128x128.png" >/dev/null
  sips -z 256 256 native/icon_1024.png --out "$dir/icon_128x128@2x.png" >/dev/null
  sips -z 256 256 native/icon_1024.png --out "$dir/icon_256x256.png" >/dev/null
  sips -z 512 512 native/icon_1024.png --out "$dir/icon_256x256@2x.png" >/dev/null
  sips -z 512 512 native/icon_1024.png --out "$dir/icon_512x512.png" >/dev/null
  cp native/icon_1024.png "$dir/icon_512x512@2x.png"
  iconutil -c icns "$dir" -o native/AppIcon.icns
  rm -rf "$dir"
else
  echo "→ 2/4 Simge mevcut, atlanıyor."
fi

echo "→ 3/4 Swift uygulaması derleniyor…"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/web"
swiftc -O -target arm64-apple-macos13.0 native/main.swift native/PDFExporter.swift -o "$APP/Contents/MacOS/Peach" -framework Cocoa -framework WebKit -framework PDFKit

echo "→ 4/4 Paketleniyor…"
cp native/Info.plist "$APP/Contents/Info.plist"
cp app/dist/index.html "$APP/Contents/Resources/web/index.html"
cp native/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$APP" >/dev/null 2>&1 || true
touch "$APP"
echo "✓ $APP hazır — çift tıkla veya: open $APP"
