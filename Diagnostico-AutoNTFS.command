#!/bin/bash
# ==============================================================================
# AutoNTFS Mac — Diagnóstico rápido de estado (Intel y Apple Silicon)
# ==============================================================================

set -u

clear
echo "=================================================================="
echo "  AutoNTFS Mac — Diagnóstico del sistema"
echo "=================================================================="
echo "Arquitectura : $(uname -m)"
echo "macOS        : $(sw_vers -productVersion)"
echo ""

echo "--- 1. Binarios requeridos ---"
for bin in ntfs-3g ntfsfix; do
  FOUND=""
  for dir in /opt/homebrew/bin /opt/homebrew/sbin /usr/local/bin /usr/local/sbin /opt/local/bin /opt/local/sbin; do
    if [[ -x "$dir/$bin" ]]; then
      FOUND="$dir/$bin"
      break
    fi
  done
  if [[ -n "$FOUND" ]]; then
    echo "  [OK] $bin -> $FOUND"
  else
    echo "  [FALTA] $bin no encontrado"
  fi
done

echo ""
echo "--- 2. Extensión macFUSE ---"
if [[ -d "/Library/Filesystems/macfuse.fs" ]]; then
  echo "  [OK] /Library/Filesystems/macfuse.fs instalado"
elif [[ -d "/opt/local/Library/Filesystems/macfuse.fs" ]]; then
  echo "  [AVISO] macFUSE en /opt/local/Library/Filesystems/macfuse.fs (falta enlace en /Library/Filesystems/macfuse.fs)"
else
  echo "  [FALTA] macFUSE no parece estar instalado"
fi

echo ""
echo "--- 3. Servicio automático (LaunchDaemon) ---"
if sudo launchctl print system/com.autontfs.automount >/dev/null 2>&1; then
  echo "  [OK] com.autontfs.automount cargado y activo"
else
  echo "  [INACTIVO] com.autontfs.automount no está cargado"
fi

echo ""
echo "--- 4. Volúmenes NTFS detectados actualmente ---"
MOUNTED_NTFS="$(mount | grep -E '(\(ntfs,|macfuse)' || true)"
if [[ -n "$MOUNTED_NTFS" ]]; then
  echo "$MOUNTED_NTFS"
else
  echo "  No hay volúmenes NTFS/macFUSE conectados en este momento."
fi

echo ""
echo "--- 5. Últimas 15 líneas del registro (/var/log/autontfs.log) ---"
if [[ -f /var/log/autontfs.log ]]; then
  tail -n 15 /var/log/autontfs.log
else
  echo "  Aún no existe el archivo de registro."
fi

echo ""
read -n 1 -s -r -p "Pulsa cualquier tecla para cerrar..."
echo ""
