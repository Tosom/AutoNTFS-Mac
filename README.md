# AutoNTFS Mac (Universal: Apple Silicon & Intel)

🌐 **Idioma / Language:** **Español** | [English](README.en.md)

Lectura y escritura automática y gratuita para discos externos NTFS en macOS, usando **macFUSE** y **ntfs-3g** mediante un servicio en segundo plano (`LaunchDaemon`) + una app nativa de barra de menú con asistente de instalación.

> Conecta cualquier pendrive o disco duro NTFS y macOS lo remontará automáticamente en lectura/escritura en 1–2 segundos.

---

## Características

- **Universal:** compatible con Mac **Apple Silicon (M1–M4)** y **Mac Intel (`x86_64`)**.
- **Automático en segundo plano:** se activa al conectar un volumen en `/Volumes` sin necesidad de abrir ninguna aplicación.
- **App nativa (`AutoNTFS.app`):**
  - Icono en la barra de menú para ver discos NTFS conectados, su modo (`Lectura/Escritura` o `Solo lectura`), abrir en Finder o expulsar con seguridad.
  - **Asistente gráfico de instalación y permisos:** instala el servicio con diálogo de contraseña nativo, comprueba dependencias y abre **Privacidad y Seguridad**, **Acceso total al disco** y **Finder** con `bash` y `ntfs-3g` listos para arrastrar.
- **Seguro por defecto:** omite volúmenes internos (`BOOTCAMP`, `Windows`).

---

## Instalación rápida (recomendada): App / DMG

1. Descarga **`AutoNTFS-Mac-Universal.dmg`** desde la [**última versión en Releases**](https://github.com/Tosom/AutoNTFS-Mac/releases/latest).
2. Abre el `.dmg` y arrastra **`AutoNTFS.app`** a la carpeta **Aplicaciones**.
3. Al ser una app gratuita sin firma de pago de Apple, la primera vez ábrela con **clic derecho → Abrir** (o desde *Ajustes del Sistema → Privacidad y Seguridad → Abrir de todas formas*).
4. En el **Asistente de instalación** que se abrirá automáticamente:
   - Pulsa **Instalar / Reparar servicio** (si falta el gestor de paquetes, en Apple Silicon abrirá Terminal para instalar **Homebrew**; en Intel usará **MacPorts**, ya que Homebrew dejó de dar soporte oficial a procesadores Intel).
   - Completa los 2 permisos de macOS indicados abajo usando los botones del propio asistente.

---

## Instalación alternativa por Terminal

Si prefieres usar los scripts directamente:

```bash
xattr -dr com.apple.quarantine . && chmod +x *.command && ./Instalar-AutoNTFS.command
```

Al terminar, el instalador te ofrecerá abrir **Acceso total al disco** y **Finder** con `/bin/bash` y `ntfs-3g` seleccionados para arrastrarlos.

---

## Permisos obligatorios de macOS (se hace 1 sola vez)

Por seguridad del sistema (TCC/SIP), ninguna app gratuita ni de pago puede saltarse estos pasos:

### 1. Acceso total al disco (Intel y Apple Silicon)
1. Abre **Ajustes del Sistema → Privacidad y Seguridad → Acceso total al disco**.
2. Añade y activa:
   - `/bin/bash`
   - La ruta real de `ntfs-3g` (por ejemplo `/opt/homebrew/Cellar/ntfs-3g-mac/<versión>/bin/ntfs-3g` en Apple Silicon, o `/opt/local/bin/ntfs-3g` / `/usr/local/Cellar/ntfs-3g-mac/<versión>/bin/ntfs-3g` en Intel).
   - *(Desde `AutoNTFS.app` o el final de `Instalar-AutoNTFS.command` puedes abrir ambos en Finder con un clic para arrastrarlos).*

### 2. Aprobar macFUSE
- **En Mac Intel:**
  1. Abre **Ajustes del Sistema → Privacidad y Seguridad**.
  2. Si aparece el aviso de **Benjamin Fleischer**, pulsa **Permitir** y reinicia el Mac una vez.
- **En Mac Apple Silicon (M1–M4):**
  1. Si nunca has habilitado extensiones de kernel en ese Mac: apágalo, mantén pulsado el botón de encendido hasta ver **Opciones → Utilidades → Utilidad de Seguridad de Arranque → Seguridad reducida** y marca *Permitir administración por parte del usuario de extensiones de kernel de desarrolladores identificados*.
  2. Reinicia, conecta el disco y si aparece **Benjamin Fleischer** en **Privacidad y Seguridad**, pulsa **Permitir** y reinicia.

### 3. Reinicia tu Mac y espera unos segundos al conectar un disco
- **Reinicia el Mac** al finalizar la instalación y los permisos para que `macFUSE` y el servicio automático entren en vigor.
- Al conectar un disco o pendrive NTFS (o justo tras iniciar sesión), **espera 2–5 segundos**: macOS lo monta primero en solo lectura y AutoNTFS lo remonta automáticamente en lectura/escritura (verás una notificación cuando esté listo).

---

## Diagnóstico y solución de problemas

- **Ver estado rápido:** ejecuta `Diagnostico-AutoNTFS.command` o abre el asistente desde el icono de la barra de menú.
- **Registro de actividad:** `/var/log/autontfs.log`
- **El disco sigue en solo lectura por "Inicio rápido" de Windows:** si `ntfs-3g` indica que la partición NTFS está en estado inseguro (*hibernation / fast restarting*), conecta el disco a un PC Windows y apaga Windows por completo (sin hibernar ni reiniciar rápido) o expúlsalo de forma segura.

---

## Compilar el `.dmg` Universal desde el código fuente

Requiere las **Command Line Tools** de Xcode (`xcode-select --install`):

```bash
chmod +x build-dmg.sh
./build-dmg.sh
```

Generará `dist/AutoNTFS.app` (binario Universal `arm64` + `x86_64`) y `dist/AutoNTFS-Mac-Universal.dmg`.

---

## Desinstalación

Usa el botón **Desinstalar** dentro de `AutoNTFS.app` o ejecuta:

```bash
./Desinstalar-AutoNTFS.command
```

---

## Licencia

Distribuido bajo licencia **MIT**. Consulta el archivo [LICENSE](LICENSE).
