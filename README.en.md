# AutoNTFS Mac (Universal: Apple Silicon & Intel)

🌐 **Language / Idioma:** [Español](README.md) | **English**

Free, automatic read & write support for external NTFS drives on macOS, using **macFUSE** and **ntfs-3g** via a background service (`LaunchDaemon`) + a native menu bar app with a guided setup assistant.

> Plug in any NTFS USB flash drive or external hard drive and macOS will automatically remount it with full read/write access in 1–2 seconds.

---

## Features

- **Universal:** compatible with **Apple Silicon (M1–M4)** and **Intel (`x86_64`)** Macs.
- **Automatic in the background:** triggers whenever a volume is mounted under `/Volumes` without needing to open any app manually.
- **Native app (`AutoNTFS.app`):**
  - Menu bar icon to view connected NTFS drives, check their mode (`Read/Write` or `Read-only`), open in Finder, or safely eject.
  - **Graphical setup & permissions assistant:** installs the service with a native password prompt, checks dependencies, and provides one-click shortcuts to **Privacy & Security**, **Full Disk Access**, and **Finder** with `bash` and `ntfs-3g` selected and ready to drag.
- **Safe by default:** skips internal volumes (`BOOTCAMP`, `Windows`).

---

## Quick Installation (Recommended): App / DMG

1. Download **`AutoNTFS-Mac-Universal.dmg`** from the [**latest Release**](https://github.com/Tosom/AutoNTFS-Mac/releases/latest).
2. Open the `.dmg` and drag **`AutoNTFS.app`** to your **Applications** folder.
3. Because this is a free app without a paid Apple Developer signature, open it the first time via **Right-click → Open** (or in *System Settings → Privacy & Security → Open Anyway*).
4. In the **Setup Assistant** window that opens automatically:
   - Click **Instalar / Reparar servicio** (*Install / Repair service*) — if no package manager is installed yet, it will open Terminal to install **Homebrew** on Apple Silicon, or **MacPorts** on Intel Macs (since Homebrew dropped official Intel support).
   - Complete the 2 macOS permission steps shown below using the assistant's built-in shortcut buttons.

---

## Alternative Installation via Terminal

If you prefer running the scripts directly:

```bash
xattr -dr com.apple.quarantine . && chmod +x *.command && ./Instalar-AutoNTFS.command
```

When finished, the installer will offer to open **Full Disk Access** and **Finder** with `/bin/bash` and `ntfs-3g` selected so you can drag them into the list.

---

## Required macOS Permissions (One-Time Setup)

Due to macOS system security (TCC/SIP), no free or paid app can skip these steps:

### 1. Full Disk Access (Intel & Apple Silicon)
1. Open **System Settings → Privacy & Security → Full Disk Access**.
2. Add and enable:
   - `/bin/bash`
   - The real binary path of `ntfs-3g` (for example `/opt/homebrew/Cellar/ntfs-3g-mac/<version>/bin/ntfs-3g` on Apple Silicon, or `/opt/local/bin/ntfs-3g` / `/usr/local/Cellar/ntfs-3g-mac/<version>/bin/ntfs-3g` on Intel).
   - *(From `AutoNTFS.app` or at the end of `Instalar-AutoNTFS.command`, you can reveal both in Finder with one click to drag them in).*

### 2. Approve macFUSE
- **On Intel Macs:**
  1. Open **System Settings → Privacy & Security**.
  2. If you see a prompt for **Benjamin Fleischer**, click **Allow** and restart your Mac once.
- **On Apple Silicon Macs (M1–M4):**
  1. If you have never enabled kernel extensions on that Mac: shut it down, press and hold the power button until **Options** appears → **Utilities → Startup Security Utility → Reduced Security**, and enable *Allow user management of kernel extensions from identified developers*.
  2. Restart, connect your drive, and if **Benjamin Fleischer** appears in **Privacy & Security**, click **Allow** and restart again.

### 3. Restart your Mac and wait a few seconds when plugging in a drive
- **Restart your Mac** after finishing the installation and permissions so `macFUSE` and the background service take effect.
- When connecting an NTFS drive (or right after logging in), **wait 2–5 seconds**: macOS mounts it read-only first, and AutoNTFS automatically remounts it in read/write mode (you will receive a notification once it is ready).

---

## Diagnostics & Troubleshooting

- **Quick status check:** run `Diagnostico-AutoNTFS.command` or open the setup assistant from the menu bar icon.
- **Activity log:** `/var/log/autontfs.log`
- **Drive stays read-only due to Windows "Fast Startup":** if `ntfs-3g` reports that the NTFS partition is in an unsafe state (*hibernation / fast restarting*), connect the drive to a Windows PC and perform a full shutdown (without hibernation or Fast Startup) or safely eject it from Windows.

---

## Building the Universal `.dmg` from Source

Requires Xcode **Command Line Tools** (`xcode-select --install`):

```bash
chmod +x build-dmg.sh
./build-dmg.sh
```

This generates `dist/AutoNTFS.app` (Universal `arm64` + `x86_64` binary) and `dist/AutoNTFS-Mac-Universal.dmg`.

---

## Uninstallation

Click **Desinstalar** (*Uninstall*) inside `AutoNTFS.app`, or run:

```bash
./Desinstalar-AutoNTFS.command
```

---

## License

Distributed under the **MIT** License. See the [LICENSE](LICENSE) file for details.
