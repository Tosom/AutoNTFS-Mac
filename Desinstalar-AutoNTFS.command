#!/bin/bash
# ==============================================================================
# AutoNTFS Mac — Desinstalador limpio
# ==============================================================================

set -u

clear
echo "=================================================================="
echo "  AutoNTFS Mac — Desinstalador"
echo "=================================================================="
echo "Este script detendrá y eliminará el servicio automático de montaje"
echo "NTFS y restaurará el comportamiento original de macOS."
echo ""
read -r -p "¿Deseas continuar con la desinstalación? (s/N): " CONFIRM
if [[ ! "$CONFIRM" =~ ^[sSyY]$ ]]; then
  echo "Desinstalación cancelada."
  exit 0
fi

sudo -v

echo "Deteniendo servicio del sistema..."
sudo launchctl bootout system /Library/LaunchDaemons/com.autontfs.automount.plist 2>/dev/null || true
sudo rm -f /Library/LaunchDaemons/com.autontfs.automount.plist
sudo rm -rf /usr/local/libexec/autontfs
sudo rm -f /var/log/autontfs.log /var/log/autontfs.log.old

if [[ -f "$HOME/Library/LaunchAgents/com.autontfs.menubar.plist" ]]; then
  launchctl bootout "gui/$(id -u)" "$HOME/Library/LaunchAgents/com.autontfs.menubar.plist" 2>/dev/null || true
  rm -f "$HOME/Library/LaunchAgents/com.autontfs.menubar.plist"
fi

if [[ -d "/Applications/AutoNTFS.app" ]]; then
  sudo rm -rf "/Applications/AutoNTFS.app"
fi

echo ""
read -r -p "¿Quieres desinstalar también ntfs-3g y macFUSE (Homebrew / MacPorts)? (s/N): " REMOVE_PKG
if [[ "$REMOVE_PKG" =~ ^[sSyY]$ ]]; then
  if [[ -x /opt/homebrew/bin/brew ]]; then
    eval "$(/opt/homebrew/bin/brew shellenv)"
    brew uninstall gromgit/fuse/ntfs-3g-mac 2>/dev/null || true
    brew uninstall --cask macfuse 2>/dev/null || true
  elif [[ -x /usr/local/bin/brew ]]; then
    eval "$(/usr/local/bin/brew shellenv)"
    brew uninstall gromgit/fuse/ntfs-3g-mac 2>/dev/null || true
    brew uninstall --cask macfuse 2>/dev/null || true
  fi
  if [[ -x /opt/local/bin/port ]]; then
    if [[ -L /Library/Filesystems/macfuse.fs ]]; then
      sudo rm -f /Library/Filesystems/macfuse.fs
    fi
    sudo /opt/local/bin/port -N uninstall ntfs-3g 2>/dev/null || true
    sudo /opt/local/bin/port -N uninstall macfuse 2>/dev/null || true
  fi
fi

echo ""
echo "AutoNTFS Mac se ha desinstalado por completo."
read -n 1 -s -r -p "Pulsa cualquier tecla para salir..."
echo ""
