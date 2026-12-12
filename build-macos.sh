#!/bin/bash
# Compila GitGlass para macOS usando solo las Command Line Tools (sin Xcode).
# Uso: ./build-macos.sh            (x86_64, macOS 26)
#      ARCH=arm64 ./build-macos.sh (Apple Silicon)
set -euo pipefail

cd "$(dirname "$0")"

APP_NAME="GitGlass"
BUNDLE_ID="com.luminous.gitglass"
# La versión de macOS sigue a la del proyecto iOS (MARKETING_VERSION).
PROJECT_VERSION="$(sed -nE 's/.*MARKETING_VERSION = ([0-9.]+);.*/\1/p' Luminous.xcodeproj/project.pbxproj | head -1)"
VERSION="${VERSION:-${PROJECT_VERSION:-3.1}}"
BUILD_NUMBER="${BUILD_NUMBER:-1}"
ARCH="${ARCH:-x86_64}"
MACOS_MIN="${MACOS_MIN:-26.0}"

BUILD_DIR="build"
APP="$BUILD_DIR/$APP_NAME.app"
ICONSET="$BUILD_DIR/AppIcon.iconset"
ICON_SRC="Luminous/Assets.xcassets/AppIcon.appiconset/AppIcon.png"

if ! command -v swiftc >/dev/null 2>&1; then
    echo "❌ No encuentro swiftc. Instala las Command Line Tools con: xcode-select --install"
    exit 1
fi

SDK="$(xcrun --sdk macosx --show-sdk-path)"

rm -rf "$APP" "$ICONSET"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$ICONSET"

# Icono .icns a partir del PNG de 1024 px del catálogo de assets.
if [[ -f "$ICON_SRC" ]]; then
    for size in 16 32 128 256 512; do
        sips -z "$size" "$size" "$ICON_SRC" \
            --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
        sips -z "$((size * 2))" "$((size * 2))" "$ICON_SRC" \
            --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
    done
    iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
fi

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "https://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>            <string>${APP_NAME}</string>
    <key>CFBundleDisplayName</key>     <string>${APP_NAME}</string>
    <key>CFBundleIdentifier</key>      <string>${BUNDLE_ID}</string>
    <key>CFBundleExecutable</key>      <string>${APP_NAME}</string>
    <key>CFBundleIconFile</key>        <string>AppIcon</string>
    <key>CFBundlePackageType</key>     <string>APPL</string>
    <key>CFBundleShortVersionString</key><string>${VERSION}</string>
    <key>CFBundleVersion</key>         <string>${BUILD_NUMBER}</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>LSMinimumSystemVersion</key>  <string>${MACOS_MIN}</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.developer-tools</string>
    <key>NSHighResolutionCapable</key> <true/>
</dict>
</plist>
PLIST

printf 'APPL????' > "$APP/Contents/PkgInfo"

SOURCES=()
while IFS= read -r -d '' file; do
    SOURCES+=("$file")
done < <(find Luminous Mac -type f -name '*.swift' -print0)

echo "Compilando ${#SOURCES[@]} archivos Swift para ${ARCH}-apple-macos${MACOS_MIN}…"
swiftc \
    -swift-version 5 \
    -parse-as-library \
    -O \
    -target "${ARCH}-apple-macos${MACOS_MIN}" \
    -sdk "$SDK" \
    "${SOURCES[@]}" \
    -o "$APP/Contents/MacOS/$APP_NAME"

# Firma ad hoc (suficiente para ejecutar en este Mac; sin diálogos de Keychain
# porque el token se guarda en un archivo 0600).
codesign --force --deep --sign - --identifier "$BUNDLE_ID" "$APP" >/dev/null

echo "✅ Listo: $APP"
echo "   open \"$APP\""

if [[ "${INSTALL:-0}" == "1" ]]; then
    DEST_DIR="${DEST_DIR:-$HOME/Applications}"
    mkdir -p "$DEST_DIR"
    rm -rf "$DEST_DIR/$APP_NAME.app"
    ditto "$APP" "$DEST_DIR/$APP_NAME.app"
    echo "📦 Instalada en $DEST_DIR/$APP_NAME.app"
fi
