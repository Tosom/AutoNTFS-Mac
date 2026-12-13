#!/bin/bash
# ==============================================================================
# AutoNTFS Mac — Servicio automático de montaje NTFS en lectura y escritura
# Destino configurado: Universal (Apple Silicon M3 + Intel x86_64)
# Instalado en: /usr/local/libexec/autontfs/autontfs-daemon.sh
# ==============================================================================

set -u

LOG_FILE="/var/log/autontfs.log"
LOCK_DIR="/var/run/autontfs.lock"
PAUSE_FLAG="/usr/local/libexec/autontfs/.paused"
EXCLUDED_VOLUMES=("BOOTCAMP" "Windows")
ONLY_EXTERNAL="true"
AUTO_REPAIR_DIRTY="true"
NOTIFY_ON_MOUNT="true"
OPEN_IN_FINDER="false"

log() {
  local ts
  ts="$(date '+%Y-%m-%d %H:%M:%S')"
  printf '[%s] %s\n' "$ts" "$1" >> "$LOG_FILE"
}

rotate_log_if_needed() {
  if [[ -f "$LOG_FILE" ]]; then
    local size
    size="$(stat -f%z "$LOG_FILE" 2>/dev/null || echo 0)"
    if (( size > 524288 )); then
      mv "$LOG_FILE" "${LOG_FILE}.old" 2>/dev/null || true
    fi
  fi
}

find_binary() {
  local name="$1"
  local candidate
  for dir in /opt/homebrew/bin /opt/homebrew/sbin /usr/local/bin /usr/local/sbin /opt/local/bin /opt/local/sbin; do
    candidate="${dir}/${name}"
    if [[ -x "$candidate" ]]; then
      if command -v perl >/dev/null 2>&1; then
        perl -MCwd -e 'print Cwd::abs_path($ARGV[0])' "$candidate" 2>/dev/null || printf '%s' "$candidate"
      else
        printf '%s' "$candidate"
      fi
      return 0
    fi
  done
  return 1
}

is_excluded() {
  local target="$1"
  local item
  for item in "${EXCLUDED_VOLUMES[@]+${EXCLUDED_VOLUMES[@]}}"; do
    if [[ "$target" == "$item" ]]; then
      return 0
    fi
  done
  return 1
}

notify_user() {
  local console_user="$1"
  local title="$2"
  local message="$3"
  [[ "$NOTIFY_ON_MOUNT" != "true" ]] && return 0
  [[ -z "$console_user" || "$console_user" == "root" || "$console_user" == "loginwindow" ]] && return 0

  local safe_msg="${message//\"/\\\"}"
  local safe_title="${title//\"/\\\"}"
  sudo -u "$console_user" /usr/bin/osascript -e "display notification \"${safe_msg}\" with title \"${safe_title}\"" >/dev/null 2>&1 || true
}

# Respetar pausa manual (si se activó desde la barra de menú o terminal)
if [[ -f "$PAUSE_FLAG" ]]; then
  exit 0
fi

# Limpiar bloqueo huérfano (> 60 segundos)
if [[ -d "$LOCK_DIR" ]]; then
  lock_mtime="$(stat -f %m "$LOCK_DIR" 2>/dev/null || echo 0)"
  now_epoch="$(date +%s)"
  if (( now_epoch - lock_mtime > 60 )); then
    rmdir "$LOCK_DIR" 2>/dev/null || true
  fi
fi

# Bloqueo atómico para evitar ejecuciones simultáneas
if ! mkdir "$LOCK_DIR" 2>/dev/null; then
  exit 0
fi
trap 'rmdir "$LOCK_DIR" 2>/dev/null || true' EXIT

rotate_log_if_needed

NTFS3G_BIN="$(find_binary ntfs-3g || true)"
NTFSFIX_BIN="$(find_binary ntfsfix || true)"

if [[ -z "$NTFS3G_BIN" ]]; then
  log "ERROR: No se encontró el binario ntfs-3g en /opt/homebrew, /usr/local ni /opt/local."
  exit 1
fi

# Esperar brevemente a que macOS complete el montaje inicial del volumen
sleep 1

CONSOLE_USER="$(stat -f '%Su' /dev/console 2>/dev/null || echo '')"
if [[ -n "$CONSOLE_USER" && "$CONSOLE_USER" != "root" && "$CONSOLE_USER" != "loginwindow" ]]; then
  USER_UID="$(id -u "$CONSOLE_USER" 2>/dev/null || echo 501)"
  USER_GID="$(id -g "$CONSOLE_USER" 2>/dev/null || echo 20)"
else
  USER_UID="501"
  USER_GID="20"
fi

# Detectar únicamente volúmenes montados con el controlador nativo (solo lectura) de macOS: "(ntfs,"
while IFS= read -r mount_line; do
  [[ -z "$mount_line" ]] && continue

  if [[ "$mount_line" =~ ^(/dev/disk[0-9]+s[0-9]+)[[:space:]]+on[[:space:]]+(/Volumes/.+)[[:space:]]+\(ntfs, ]]; then
    DEV="${BASH_REMATCH[1]}"
    MOUNT_POINT="${BASH_REMATCH[2]}"
    VOL_NAME="$(basename "$MOUNT_POINT")"

    if is_excluded "$VOL_NAME"; then
      log "OMITIDO: '${VOL_NAME}' (${DEV}) está en la lista de exclusión."
      continue
    fi

    if [[ "$ONLY_EXTERNAL" == "true" ]]; then
      IS_INTERNAL="$(/usr/sbin/diskutil info "$DEV" 2>/dev/null | awk -F: '/Device Location:/ {gsub(/^[[:space:]]+|[[:space:]]+$/, "", $2); print $2}')"
      if [[ "$IS_INTERNAL" == "Internal" ]]; then
        log "OMITIDO: '${VOL_NAME}' (${DEV}) es una partición interna."
        continue
      fi
    fi

    log "DETECTADO NTFS solo lectura: '${VOL_NAME}' en ${DEV}. Remontando en lectura/escritura..."

    if ! /usr/sbin/diskutil unmount "$DEV" >/dev/null 2>&1; then
      /sbin/umount "$MOUNT_POINT" >/dev/null 2>&1 || {
        log "ERROR: No se pudo desmontar '${VOL_NAME}' (${DEV}) porque está en uso."
        continue
      }
    fi

    if [[ "$AUTO_REPAIR_DIRTY" == "true" && -n "$NTFSFIX_BIN" ]]; then
      "$NTFSFIX_BIN" -d "$DEV" >/dev/null 2>&1 || true
    fi

    mkdir -p "$MOUNT_POINT"

    # Evitar comas en el nombre visible pasado como opción FUSE
    SAFE_VOLNAME="${VOL_NAME//,/ }"

    if "$NTFS3G_BIN" "$DEV" "$MOUNT_POINT" \
    -o local \
    -o allow_other \
    -o auto_xattr \
    -o auto_cache \
    -o noatime \
      -o uid="${USER_UID}",gid="${USER_GID}" \
      -o volname="${SAFE_VOLNAME}" >> "$LOG_FILE" 2>&1; then
      log "LISTO: '${VOL_NAME}' (${DEV}) montado con lectura y escritura completas en ${MOUNT_POINT}."
      notify_user "$CONSOLE_USER" "AutoNTFS Mac" "'${VOL_NAME}' listo con lectura y escritura."

      if [[ "$OPEN_IN_FINDER" == "true" && -n "$CONSOLE_USER" && "$CONSOLE_USER" != "root" ]]; then
        sudo -u "$CONSOLE_USER" /usr/bin/open "$MOUNT_POINT" >/dev/null 2>&1 || true
      fi
    else
      log "ERROR: Falló el montaje NTFS-3G en '${VOL_NAME}' (${DEV}). Reintentando montaje nativo de respaldo..."
      rmdir "$MOUNT_POINT" 2>/dev/null || true
      /usr/sbin/diskutil mount "$DEV" >/dev/null 2>&1 || true
      notify_user "$CONSOLE_USER" "AutoNTFS Mac" "No se pudo montar '${VOL_NAME}' en escritura (posible Inicio Rápido de Windows)."
    fi
  fi
done < <(/sbin/mount)

exit 0
