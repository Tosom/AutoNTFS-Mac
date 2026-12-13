#!/bin/bash
# ==============================================================================
# AutoNTFS Mac — Compilador Universal (.app + .dmg para Apple Silicon e Intel)
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
DIST_DIR="$SCRIPT_DIR/dist"
APP_BUNDLE="$DIST_DIR/AutoNTFS.app"
DMG_PATH="$DIST_DIR/AutoNTFS-Mac-Universal.dmg"
STAGE_DIR="$DIST_DIR/dmg-stage"

echo "Limpiando compilaciones anteriores..."
rm -rf "$DIST_DIR"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources" "$STAGE_DIR"

SWIFTC_EXTRA_ARGS=()
CLT_SWIFT_INC="/Library/Developer/CommandLineTools/usr/include/swift"
VFS_TMP_DIR=""
cleanup_vfs() {
  if [[ -n "$VFS_TMP_DIR" && -d "$VFS_TMP_DIR" ]]; then
    rm -rf "$VFS_TMP_DIR"
  fi
}
trap cleanup_vfs EXIT

if [[ -f "$CLT_SWIFT_INC/module.modulemap" && -f "$CLT_SWIFT_INC/bridging.modulemap" ]]; then
  VFS_TMP_DIR="$(mktemp -d)"
  : > "$VFS_TMP_DIR/empty.modulemap"
  cat <<EOF > "$VFS_TMP_DIR/vfs.json"
{
  "version": 0,
  "roots": [
    {
      "name": "$CLT_SWIFT_INC",
      "type": "directory",
      "contents": [
        {
          "name": "module.modulemap",
          "type": "file",
          "external-contents": "$VFS_TMP_DIR/empty.modulemap"
        }
      ]
    }
  ]
}
EOF
  SWIFTC_EXTRA_ARGS+=(-vfsoverlay "$VFS_TMP_DIR/vfs.json")
fi

echo "Compilando binario Universal (arm64 + x86_64)..."
swiftc "$SCRIPT_DIR/src/AutoNTFSApp.swift" \
  -target arm64-apple-macosx13.0 \
  -framework Cocoa \
  -O \
  "${SWIFTC_EXTRA_ARGS[@]+"${SWIFTC_EXTRA_ARGS[@]}"}" \
  -o "$DIST_DIR/AutoNTFS-arm64"

swiftc "$SCRIPT_DIR/src/AutoNTFSApp.swift" \
  -target x86_64-apple-macosx13.0 \
  -framework Cocoa \
  -O \
  "${SWIFTC_EXTRA_ARGS[@]+"${SWIFTC_EXTRA_ARGS[@]}"}" \
  -o "$DIST_DIR/AutoNTFS-x86_64"

lipo -create "$DIST_DIR/AutoNTFS-arm64" "$DIST_DIR/AutoNTFS-x86_64" \
  -output "$APP_BUNDLE/Contents/MacOS/AutoNTFS"
rm -f "$DIST_DIR/AutoNTFS-arm64" "$DIST_DIR/AutoNTFS-x86_64"
chmod +x "$APP_BUNDLE/Contents/MacOS/AutoNTFS"

echo "Copiando recursos internos del daemon..."
cp "$SCRIPT_DIR/daemon/autontfs-daemon.sh" "$APP_BUNDLE/Contents/Resources/autontfs-daemon.sh"
cp "$SCRIPT_DIR/daemon/com.autontfs.automount.plist" "$APP_BUNDLE/Contents/Resources/com.autontfs.automount.plist"

cat <<'APPPLIST' > "$APP_BUNDLE/Contents/Info.plist"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key>
  <string>AutoNTFS</string>
  <key>CFBundleIdentifier</key>
  <string>com.autontfs.menubar</string>
  <key>CFBundleName</key>
  <string>AutoNTFS</string>
  <key>CFBundleDisplayName</key>
  <string>AutoNTFS Mac</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>1.1</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>LSMinimumSystemVersion</key>
  <string>13.0</string>
  <key>LSUIElement</key>
  <true/>
</dict>
</plist>
APPPLIST

# Firma ad-hoc para coherencia del bundle en Apple Silicon e Intel
codesign --force --deep --sign - "$APP_BUNDLE" >/dev/null 2>&1 || true

echo "Creando imagen DMG en $DMG_PATH..."
cp -R "$APP_BUNDLE" "$STAGE_DIR/"
ln -s /Applications "$STAGE_DIR/Applications"

hdiutil create -volname "AutoNTFS Mac" \
  -srcfolder "$STAGE_DIR" \
  -ov -format UDZO \
  "$DMG_PATH" >/dev/null

rm -rf "$STAGE_DIR"

echo ""
echo "¡Listo!"
echo "  App : $APP_BUNDLE"
echo "  DMG : $DMG_PATH"
lipo -info "$APP_BUNDLE/Contents/MacOS/AutoNTFS"
