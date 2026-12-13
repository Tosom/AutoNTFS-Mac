#!/bin/bash
# ==============================================================================
# AutoNTFS Mac — Instalador Automático Universal (Apple Silicon M3 + Intel)
# ==============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ARCH="$(uname -m)"
MACOS_VER="$(sw_vers -productVersion)"

clear
echo "=================================================================="
echo "  AutoNTFS Mac — Instalador de lectura y escritura NTFS automática"
echo "=================================================================="
echo "  Arquitectura detectada : $ARCH"
echo "  Versión de macOS       : $MACOS_VER"
echo "=================================================================="
echo ""

echo "Modo Universal activo: compatible automáticamente con Apple Silicon (M1-M4) e Intel."

if [[ "$ARCH" == "arm64" ]]; then
  BREW_PREFIX="/opt/homebrew"
else
  BREW_PREFIX="/usr/local"
fi

# 1. Comprobar o instalar Homebrew
echo ""
echo "[1/6] Verificando Homebrew..."
if [[ -x "$BREW_PREFIX/bin/brew" ]]; then
  eval "$("$BREW_PREFIX/bin/brew" shellenv)"
elif command -v brew >/dev/null 2>&1; then
  eval "$(brew shellenv)"
else
  echo "Homebrew no está instalado. Iniciando instalación oficial de Homebrew..."
  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  eval "$("$BREW_PREFIX/bin/brew" shellenv)"
fi

# 2. Instalar macFUSE y ntfs-3g-mac
echo ""
echo "[2/6] Instalando controlador macFUSE y soporte NTFS-3G..."
if ! brew list --cask macfuse >/dev/null 2>&1; then
  brew install --cask macfuse
else
  echo "macFUSE ya está instalado."
fi

brew tap gromgit/fuse >/dev/null 2>&1 || true
if ! brew list gromgit/fuse/ntfs-3g-mac >/dev/null 2>&1; then
  brew install gromgit/fuse/ntfs-3g-mac
else
  echo "ntfs-3g-mac ya está instalado."
fi

# 3. Solicitar permisos de administrador para instalar el servicio del sistema
echo ""
echo "[3/6] Configurando servicio automático del sistema (se pedirá tu contraseña de Mac)..."
sudo -v

sudo mkdir -p /usr/local/libexec/autontfs
sudo cp "$SCRIPT_DIR/daemon/autontfs-daemon.sh" /usr/local/libexec/autontfs/autontfs-daemon.sh
sudo chown root:wheel /usr/local/libexec/autontfs/autontfs-daemon.sh
sudo chmod 755 /usr/local/libexec/autontfs/autontfs-daemon.sh

sudo cp "$SCRIPT_DIR/daemon/com.autontfs.automount.plist" /Library/LaunchDaemons/com.autontfs.automount.plist
sudo chown root:wheel /Library/LaunchDaemons/com.autontfs.automount.plist
sudo chmod 644 /Library/LaunchDaemons/com.autontfs.automount.plist

sudo touch /var/log/autontfs.log
sudo chmod 644 /var/log/autontfs.log

# 4. Activar LaunchDaemon en macOS
echo ""
echo "[4/6] Activando servicio en segundo plano (LaunchDaemon)..."
sudo launchctl bootout system /Library/LaunchDaemons/com.autontfs.automount.plist 2>/dev/null || true
sudo launchctl bootstrap system /Library/LaunchDaemons/com.autontfs.automount.plist
sudo launchctl enable system/com.autontfs.automount

# 5. Ejecutar comprobación inmediata sobre discos NTFS ya conectados
echo ""
echo "[5/6] Comprobando si ya hay discos NTFS conectados..."
sudo /usr/local/libexec/autontfs/autontfs-daemon.sh || true

# 6. Compilar e instalar la app de barra de menú + asistente (AutoNTFS.app)
SWIFT_SRC=""
if [[ -f "$SCRIPT_DIR/src/AutoNTFSApp.swift" ]]; then
  SWIFT_SRC="$SCRIPT_DIR/src/AutoNTFSApp.swift"
elif [[ -f "$SCRIPT_DIR/src/AutoNTFSBar.swift" ]]; then
  SWIFT_SRC="$SCRIPT_DIR/src/AutoNTFSBar.swift"
fi

if [[ -n "$SWIFT_SRC" ]] && command -v swiftc >/dev/null 2>&1; then
  echo ""
  echo "[6/6] Compilando app de barra de menú y asistente (/Applications/AutoNTFS.app)..."
  APP_BUNDLE="/Applications/AutoNTFS.app"
  sudo rm -rf "$APP_BUNDLE"
  sudo mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"
  sudo cp "$SCRIPT_DIR/daemon/autontfs-daemon.sh" "$APP_BUNDLE/Contents/Resources/autontfs-daemon.sh"
  sudo cp "$SCRIPT_DIR/daemon/com.autontfs.automount.plist" "$APP_BUNDLE/Contents/Resources/com.autontfs.automount.plist"

  if sudo swiftc "$SWIFT_SRC" -framework Cocoa -O -o "$APP_BUNDLE/Contents/MacOS/AutoNTFS" 2>/tmp/autontfs_swiftc.err; then
    cat <<'APPPLIST' | sudo tee "$APP_BUNDLE/Contents/Info.plist" >/dev/null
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
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>1.0</string>
  <key>LSUIElement</key>
  <true/>
</dict>
</plist>
APPPLIST

    # Registrar inicio automático en la sesión del usuario
    AGENT_DIR="$HOME/Library/LaunchAgents"
    mkdir -p "$AGENT_DIR"
    cat <<'AGENTPLIST' > "$AGENT_DIR/com.autontfs.menubar.plist"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>com.autontfs.menubar</string>
  <key>ProgramArguments</key>
  <array>
    <string>/Applications/AutoNTFS.app/Contents/MacOS/AutoNTFS</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
</dict>
</plist>
AGENTPLIST

    launchctl bootout "gui/$(id -u)" "$AGENT_DIR/com.autontfs.menubar.plist" 2>/dev/null || true
    launchctl bootstrap "gui/$(id -u)" "$AGENT_DIR/com.autontfs.menubar.plist" 2>/dev/null || true
    echo "Icono de barra de menú instalado. Recuerda: incluso si lo cierras, el montaje NTFS sigue funcionando automáticamente."
  else
    sudo rm -rf "$APP_BUNDLE"
    echo "Aviso: no se pudo compilar el icono opcional de barra de menú (el servicio NTFS sigue activo)."
    if grep -q "redefinition of module 'SwiftBridging'" /tmp/autontfs_swiftc.err 2>/dev/null; then
      echo "  (Causa detectada: Command Line Tools tiene duplicado module.modulemap y bridging.modulemap)."
    fi
  fi
  rm -f /tmp/autontfs_swiftc.err
else
  echo ""
  echo "[6/6] Omitiendo app de barra de menú (el servicio automático en segundo plano ya está activo)."
fi

# Resolver ruta real de ntfs-3g para facilitar Acceso total al disco
NTFS3G_LINK="$BREW_PREFIX/bin/ntfs-3g"
if [[ ! -x "$NTFS3G_LINK" ]]; then
  NTFS3G_LINK="$(command -v ntfs-3g 2>/dev/null || true)"
fi
NTFS3G_REAL="$NTFS3G_LINK"
if [[ -n "$NTFS3G_LINK" ]] && command -v perl >/dev/null 2>&1; then
  NTFS3G_REAL="$(perl -MCwd -e 'print Cwd::abs_path($ARGV[0])' "$NTFS3G_LINK" 2>/dev/null || printf '%s' "$NTFS3G_LINK")"
fi

echo ""
echo "=================================================================="
echo "  ¡Instalación completada!"
echo "=================================================================="
echo ""
if [[ "$ARCH" == "arm64" ]]; then
  echo "PASOS FINALES EN MAC APPLE SILICON (M1-M4):"
  echo "  1. Si aún no habilitaste extensiones de kernel en este Mac:"
  echo "     Apaga el Mac -> Mantén pulsado el botón de encendido hasta ver"
  echo "     'Opciones' -> Utilidades -> Utilidad de Seguridad de Arranque ->"
  echo "     Seguridad reducida -> Marca 'Permitir administración por parte del"
  echo "     usuario de extensiones de kernel de desarrolladores identificados'."
  echo "  2. En Ajustes del Sistema -> Privacidad y Seguridad:"
  echo "     - Si aparece 'Benjamin Fleischer' (macFUSE), pulsa 'Permitir' y reinicia."
  echo "     - En 'Acceso total al disco', añade y activa:"
else
  echo "PASOS FINALES EN MAC INTEL:"
  echo "  1. En Ajustes del Sistema -> Privacidad y Seguridad:"
  echo "     - Si aparece 'Benjamin Fleischer' (macFUSE), pulsa 'Permitir' y reinicia."
  echo "     - En 'Acceso total al disco', añade y activa:"
fi
echo "         * /bin/bash"
if [[ -n "$NTFS3G_REAL" ]]; then
  echo "         * $NTFS3G_REAL"
fi
echo ""
if [[ -n "$NTFS3G_REAL" && -x "$NTFS3G_REAL" ]]; then
  read -r -p "¿Abrir ahora Acceso total al disco y Finder con ambos archivos para arrastrarlos? (S/n): " OPEN_FDA
  if [[ -z "$OPEN_FDA" || "$OPEN_FDA" =~ ^[sSyY]$ ]]; then
    open "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles" 2>/dev/null || true
    open -R /bin/bash "$NTFS3G_REAL" 2>/dev/null || true
  fi
fi
echo ""
read -n 1 -s -r -p "Pulsa cualquier tecla para cerrar esta ventana..."
echo ""
