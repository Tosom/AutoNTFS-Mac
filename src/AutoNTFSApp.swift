import Cocoa

// MARK: - Models & Helpers

struct NtfsVolume {
    let device: String
    let mountPoint: String
    let name: String
    let isWritable: Bool
}

enum ShellHelper {
    @discardableResult
    static func run(_ launchPath: String, args: [String] = [], extraEnv: [String: String] = [:]) -> (code: Int32, out: String, err: String) {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: launchPath)
        task.arguments = args
        var env = ProcessInfo.processInfo.environment
        let defaultPath = "/opt/homebrew/bin:/opt/homebrew/sbin:/usr/local/bin:/usr/local/sbin:/usr/bin:/bin:/usr/sbin:/sbin"
        if let existingPath = env["PATH"], !existingPath.isEmpty {
            env["PATH"] = "\(defaultPath):\(existingPath)"
        } else {
            env["PATH"] = defaultPath
        }
        for (k, v) in extraEnv {
            env[k] = v
        }
        task.environment = env
        let outPipe = Pipe()
        let errPipe = Pipe()
        task.standardOutput = outPipe
        task.standardError = errPipe
        do {
            try task.run()
            task.waitUntilExit()
        } catch {
            return (-1, "", error.localizedDescription)
        }
        let out = String(data: outPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        let err = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        return (task.terminationStatus, out.trimmingCharacters(in: .whitespacesAndNewlines), err.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    static func shellQuote(_ value: String) -> String {
        "'\(value.replacingOccurrences(of: "'", with: "'\\''"))'"
    }

    static func runBrewCaskWithAskpass(_ brewPath: String, args: [String]) -> (code: Int32, out: String, err: String) {
        let fm = FileManager.default
        let askpassURL = fm.temporaryDirectory.appendingPathComponent("autontfs-askpass-\(UUID().uuidString).sh")
        let script = """
        #!/bin/bash
        /usr/bin/osascript -e 'Tell application "System Events" to display dialog "AutoNTFS Mac necesita tu contraseña de administrador para instalar macFUSE:" default answer "" with hidden answer with title "AutoNTFS Mac"' -e 'text returned of result' 2>/dev/null
        """
        do {
            try script.write(to: askpassURL, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: askpassURL.path)
        } catch {
            return run(brewPath, args: args)
        }
        defer { try? fm.removeItem(at: askpassURL) }
        return run(brewPath, args: args, extraEnv: ["SUDO_ASKPASS": askpassURL.path])
    }

    static func findBinary(_ name: String) -> String? {
        let dirs = [
            "/opt/homebrew/bin", "/opt/homebrew/sbin",
            "/usr/local/bin", "/usr/local/sbin",
            "/opt/local/bin", "/opt/local/sbin"
        ]
        let fm = FileManager.default
        for dir in dirs {
            let candidate = "\(dir)/\(name)"
            if fm.isExecutableFile(atPath: candidate) {
                return URL(fileURLWithPath: candidate).resolvingSymlinksInPath().path
            }
        }
        return nil
    }

    static func findBrew() -> String? {
        let candidates = ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    static func findPort() -> String? {
        let candidate = "/opt/local/bin/port"
        return FileManager.default.isExecutableFile(atPath: candidate) ? candidate : nil
    }

    static func isMacFuseInstalled() -> Bool {
        let fm = FileManager.default
        return fm.fileExists(atPath: "/Library/Filesystems/macfuse.fs") ||
               fm.fileExists(atPath: "/opt/local/Library/Filesystems/macfuse.fs")
    }

    static func architecture() -> String {
        #if arch(arm64)
        return "arm64"
        #else
        return "x86_64"
        #endif
    }

    static func runAdminScript(_ script: String) -> (ok: Bool, output: String) {
        let escaped = script
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let appleScript = "do shell script \"\(escaped)\" with administrator privileges"
        let res = run("/usr/bin/osascript", args: ["-e", appleScript])
        return (res.code == 0, res.out.isEmpty ? res.err : res.out)
    }
}

// MARK: - Setup & Status Window Controller

final class SetupWindowController: NSWindowController {
    private var statusLabels: [String: NSTextField] = [:]
    private var summaryLabel: NSTextField!
    private var logView: NSTextView!
    private var installButton: NSButton!
    private var revealButton: NSButton!
    private var isBusy = false

    convenience init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 700, height: 600),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "AutoNTFS Mac — Asistente de Instalación y Estado"
        window.minSize = NSSize(width: 660, height: 540)
        window.center()
        window.isReleasedWhenClosed = false
        self.init(window: window)
        setupUI()
        refreshStatus()
    }

    private func setupUI() {
        guard let content = window?.contentView else { return }

        let root = NSStackView()
        root.orientation = .vertical
        root.alignment = .leading
        root.spacing = 12
        root.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(root)

        NSLayoutConstraint.activate([
            root.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            root.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            root.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            root.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20)
        ])

        let titleLabel = NSTextField(labelWithString: "AutoNTFS Mac (Universal: Apple Silicon & Intel)")
        titleLabel.font = NSFont.boldSystemFont(ofSize: 16)
        root.addArrangedSubview(titleLabel)

        let arch = ShellHelper.architecture()
        let archText = arch == "arm64" ? "Apple Silicon (\(arch))" : "Intel (\(arch))"
        let osVer = ProcessInfo.processInfo.operatingSystemVersionString
        let sysLabel = NSTextField(labelWithString: "Equipo: \(archText) • macOS \(osVer)")
        sysLabel.textColor = .secondaryLabelColor
        root.addArrangedSubview(sysLabel)

        // Status grid
        let statusBox = NSBox()
        statusBox.title = "Estado del sistema"
        statusBox.contentViewMargins = NSSize(width: 12, height: 10)
        statusBox.translatesAutoresizingMaskIntoConstraints = false
        let statusStack = NSStackView()
        statusStack.orientation = .vertical
        statusStack.alignment = .leading
        statusStack.spacing = 6
        statusStack.translatesAutoresizingMaskIntoConstraints = false
        if let statusContent = statusBox.contentView {
            statusContent.addSubview(statusStack)
            NSLayoutConstraint.activate([
                statusStack.topAnchor.constraint(equalTo: statusContent.topAnchor),
                statusStack.leadingAnchor.constraint(equalTo: statusContent.leadingAnchor),
                statusStack.trailingAnchor.constraint(equalTo: statusContent.trailingAnchor),
                statusStack.bottomAnchor.constraint(equalTo: statusContent.bottomAnchor)
            ])
        }

        let keys = [
            ("pkgmgr", "Gestor de paquetes"),
            ("macfuse", "Controlador macFUSE"),
            ("ntfs3g", "Soporte NTFS-3G"),
            ("daemon", "Servicio automático (LaunchDaemon)")
        ]
        for (key, label) in keys {
            let row = NSTextField(labelWithString: "Comprobando \(label)...")
            row.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
            row.lineBreakMode = .byTruncatingMiddle
            row.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            statusLabels[key] = row
            statusStack.addArrangedSubview(row)
        }
        summaryLabel = NSTextField(wrappingLabelWithString: "")
        summaryLabel.font = NSFont.boldSystemFont(ofSize: 12)
        summaryLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        statusStack.addArrangedSubview(summaryLabel)
        summaryLabel.widthAnchor.constraint(equalTo: statusStack.widthAnchor).isActive = true

        root.addArrangedSubview(statusBox)
        statusBox.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true

        // Action buttons row 1 (Install / Refresh / Uninstall / Close)
        let row1 = NSStackView()
        row1.orientation = .horizontal
        row1.spacing = 10

        installButton = NSButton(title: "Instalar / Reparar servicio", target: self, action: #selector(runInstall))
        installButton.bezelStyle = .rounded
        installButton.keyEquivalent = "\r"

        let refreshBtn = NSButton(title: "Actualizar estado", target: self, action: #selector(refreshStatus))
        refreshBtn.bezelStyle = .rounded

        let uninstallBtn = NSButton(title: "Desinstalar", target: self, action: #selector(runUninstall))
        uninstallBtn.bezelStyle = .rounded

        let closeBtn = NSButton(title: "Cerrar asistente", target: self, action: #selector(closeAssistant))
        closeBtn.bezelStyle = .rounded

        row1.addArrangedSubview(installButton)
        row1.addArrangedSubview(refreshBtn)
        row1.addArrangedSubview(uninstallBtn)
        row1.addArrangedSubview(closeBtn)
        root.addArrangedSubview(row1)

        // Permissions helper box
        let permBox = NSBox()
        permBox.title = "Permisos necesarios en macOS (1 sola vez)"
        permBox.contentViewMargins = NSSize(width: 12, height: 10)
        permBox.translatesAutoresizingMaskIntoConstraints = false
        let permStack = NSStackView()
        permStack.orientation = .vertical
        permStack.alignment = .leading
        permStack.spacing = 8
        permStack.translatesAutoresizingMaskIntoConstraints = false
        if let permContent = permBox.contentView {
            permContent.addSubview(permStack)
            NSLayoutConstraint.activate([
                permStack.topAnchor.constraint(equalTo: permContent.topAnchor),
                permStack.leadingAnchor.constraint(equalTo: permContent.leadingAnchor),
                permStack.trailingAnchor.constraint(equalTo: permContent.trailingAnchor),
                permStack.bottomAnchor.constraint(equalTo: permContent.bottomAnchor)
            ])
        }

        let permHelp: String
        if arch == "arm64" {
            permHelp = "1. En Apple Silicon: asegúrate de tener 'Seguridad reducida' + extensiones de kernel permitidas en Recuperación.\n2. Si aparece 'Benjamin Fleischer' en Privacidad y Seguridad, pulsa Permitir.\n3. En 'Acceso total al disco', arrastra bash y ntfs-3g usando los botones de abajo.\n4. REINICIA el Mac al terminar; luego, al conectar un disco NTFS, espera unos segundos (2-5 s) hasta que se remonte en lectura/escritura."
        } else {
            permHelp = "1. Si aparece 'Benjamin Fleischer' en Privacidad y Seguridad, pulsa Permitir.\n2. En 'Acceso total al disco', arrastra bash y ntfs-3g usando los botones de abajo.\n3. REINICIA el Mac al terminar; luego, al conectar un disco NTFS, espera unos segundos (2-5 s) hasta que se remonte en lectura/escritura."
        }
        let permInfo = NSTextField(wrappingLabelWithString: permHelp)
        permInfo.font = NSFont.systemFont(ofSize: 12)
        permInfo.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        permStack.addArrangedSubview(permInfo)
        permInfo.widthAnchor.constraint(equalTo: permStack.widthAnchor).isActive = true

        let permButtons = NSStackView()
        permButtons.orientation = .horizontal
        permButtons.spacing = 10

        let openPrivacyBtn = NSButton(title: "Abrir Privacidad y Seguridad", target: self, action: #selector(openPrivacy))
        openPrivacyBtn.bezelStyle = .rounded

        let openFDABtn = NSButton(title: "Abrir Acceso total al disco", target: self, action: #selector(openFullDiskAccess))
        openFDABtn.bezelStyle = .rounded

        revealButton = NSButton(title: "Mostrar bash y ntfs-3g en Finder", target: self, action: #selector(revealBinaries))
        revealButton.bezelStyle = .rounded

        permButtons.addArrangedSubview(openPrivacyBtn)
        permButtons.addArrangedSubview(openFDABtn)
        permButtons.addArrangedSubview(revealButton)
        permStack.addArrangedSubview(permButtons)

        root.addArrangedSubview(permBox)
        permBox.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true

        // Log output
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.setContentHuggingPriority(.defaultLow, for: .vertical)

        logView = NSTextView(frame: NSRect(x: 0, y: 0, width: 100, height: 150))
        logView.minSize = NSSize(width: 0, height: 150)
        logView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        logView.isEditable = false
        logView.isSelectable = true
        logView.isVerticallyResizable = true
        logView.isHorizontallyResizable = false
        logView.autoresizingMask = [.width]
        logView.textContainer?.widthTracksTextView = true
        logView.textContainer?.containerSize = NSSize(width: 100, height: CGFloat.greatestFiniteMagnitude)
        logView.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        scroll.documentView = logView
        root.addArrangedSubview(scroll)
        scroll.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
        scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 150).isActive = true
    }

    private func appendLog(_ text: String) {
        DispatchQueue.main.async {
            self.logView.string += text + "\n"
            self.logView.scrollToEndOfDocument(nil)
        }
    }

    @objc func refreshStatus() {
        let brewPath = ShellHelper.findBrew()
        let portPath = ShellHelper.findPort()
        if let brewPath {
            statusLabels["pkgmgr"]?.stringValue = "[OK] Homebrew: \(brewPath)"
        } else if let portPath {
            statusLabels["pkgmgr"]?.stringValue = "[OK] MacPorts: \(portPath)"
        } else if ShellHelper.architecture() == "x86_64" {
            statusLabels["pkgmgr"]?.stringValue = "[FALTA] MacPorts (se instalará en Terminal; Homebrew ya no soporta Intel)"
        } else {
            statusLabels["pkgmgr"]?.stringValue = "[FALTA] Homebrew (se instalará en Terminal si falta)"
        }

        let fm = FileManager.default
        if fm.fileExists(atPath: "/Library/Filesystems/macfuse.fs") {
            statusLabels["macfuse"]?.stringValue = "[OK] macFUSE instalado (/Library/Filesystems/macfuse.fs)"
        } else if fm.fileExists(atPath: "/opt/local/Library/Filesystems/macfuse.fs") {
            statusLabels["macfuse"]?.stringValue = "[AVISO] macFUSE en MacPorts (pulsa Instalar/Reparar para enlazar)"
        } else {
            statusLabels["macfuse"]?.stringValue = "[FALTA] macFUSE no instalado"
        }

        let ntfs3gPath = ShellHelper.findBinary("ntfs-3g")
        statusLabels["ntfs3g"]?.stringValue = ntfs3gPath != nil ? "[OK] ntfs-3g: \(ntfs3gPath!)" : "[FALTA] ntfs-3g no instalado"
        revealButton.isEnabled = (ntfs3gPath != nil)

        let daemonPlist = fm.fileExists(atPath: "/Library/LaunchDaemons/com.autontfs.automount.plist")
        let daemonScript = fm.fileExists(atPath: "/usr/local/libexec/autontfs/autontfs-daemon.sh")
        let launchRes = ShellHelper.run("/bin/launchctl", args: ["print", "system/com.autontfs.automount"])
        let daemonOK = daemonPlist && daemonScript && launchRes.code == 0
        if daemonOK {
            statusLabels["daemon"]?.stringValue = "[OK] Servicio automático cargado y activo"
        } else if daemonPlist && daemonScript {
            statusLabels["daemon"]?.stringValue = "[AVISO] Archivos instalados, falta cargar LaunchDaemon"
        } else {
            statusLabels["daemon"]?.stringValue = "[PENDIENTE] Servicio automático no instalado"
        }

        let macfuseLinked = fm.fileExists(atPath: "/Library/Filesystems/macfuse.fs")
        if macfuseLinked && ntfs3gPath != nil && daemonOK {
            summaryLabel.stringValue = "Todo está OK e instalado. Si acabas de instalarlo, completa los permisos, reinicia tu Mac y cierra este asistente."
            summaryLabel.textColor = .systemGreen
        } else {
            summaryLabel.stringValue = "Pulsa 'Instalar / Reparar servicio' para completar la instalación."
            summaryLabel.textColor = .secondaryLabelColor
        }
    }

    @objc private func runInstall() {
        guard !isBusy else { return }
        isBusy = true
        installButton.isEnabled = false
        logView.string = ""
        appendLog("Iniciando instalación de AutoNTFS Mac...")

        DispatchQueue.global(qos: .userInitiated).async {
            let fm = FileManager.default
            guard let resURL = Bundle.main.resourceURL else {
                self.appendLog("ERROR: No se encontraron los recursos internos de la app.")
                self.finishBusy()
                return
            }

            let daemonSrc = resURL.appendingPathComponent("autontfs-daemon.sh").path
            let plistSrc = resURL.appendingPathComponent("com.autontfs.automount.plist").path

            guard fm.fileExists(atPath: daemonSrc), fm.fileExists(atPath: plistSrc) else {
                self.appendLog("ERROR: Faltan autontfs-daemon.sh o com.autontfs.automount.plist en Resources.")
                self.finishBusy()
                return
            }

            // 1. Check Homebrew or MacPorts
            if let brew = ShellHelper.findBrew() {
                // 2a. Install macFUSE & ntfs-3g-mac with Homebrew
                if !ShellHelper.isMacFuseInstalled() {
                    self.appendLog("Instalando macFUSE con Homebrew (puede pedir tu contraseña)...")
                    let r = ShellHelper.runBrewCaskWithAskpass(brew, args: ["install", "--cask", "macfuse"])
                    if !r.out.isEmpty { self.appendLog(r.out) }
                    if !r.err.isEmpty { self.appendLog(r.err) }
                    if r.code != 0 && !ShellHelper.isMacFuseInstalled() {
                        self.appendLog("ERROR: No se pudo instalar macFUSE. Comprueba tu conexión o instálalo en Terminal con: brew install --cask macfuse")
                        self.finishBusy()
                        return
                    }
                } else {
                    self.appendLog("macFUSE ya está instalado.")
                }

                if ShellHelper.findBinary("ntfs-3g") == nil {
                    self.appendLog("Instalando gromgit/fuse/ntfs-3g-mac con Homebrew...")
                    _ = ShellHelper.run(brew, args: ["tap", "gromgit/fuse"])
                    let r = ShellHelper.run(brew, args: ["install", "gromgit/fuse/ntfs-3g-mac"])
                    if !r.out.isEmpty { self.appendLog(r.out) }
                    if !r.err.isEmpty { self.appendLog(r.err) }
                    if r.code != 0 || ShellHelper.findBinary("ntfs-3g") == nil {
                        self.appendLog("ERROR: No se pudo instalar ntfs-3g-mac.")
                        self.finishBusy()
                        return
                    }
                } else {
                    self.appendLog("ntfs-3g-mac ya está instalado.")
                }
            } else if let port = ShellHelper.findPort() {
                // 2b. Install macFUSE & ntfs-3g with MacPorts (Intel / fallback)
                let needsMacFuse = !ShellHelper.isMacFuseInstalled()
                let needsNtfs3g = ShellHelper.findBinary("ntfs-3g") == nil
                let needsLink = !fm.fileExists(atPath: "/Library/Filesystems/macfuse.fs")

                if needsMacFuse || needsNtfs3g || needsLink {
                    self.appendLog("Instalando/enlazando macFUSE y ntfs-3g con MacPorts (puede pedir tu contraseña y tardar 1-2 minutos)...")
                    var portCmds: [String] = []
                    if needsMacFuse {
                        portCmds.append("\(port) -N install macfuse")
                    }
                    if needsNtfs3g {
                        portCmds.append("\(port) -N install ntfs-3g")
                    }
                    portCmds.append("if [ ! -e /Library/Filesystems/macfuse.fs ] && [ -d /opt/local/Library/Filesystems/macfuse.fs ]; then ln -s /opt/local/Library/Filesystems/macfuse.fs /Library/Filesystems/macfuse.fs; fi")

                    let portRes = ShellHelper.runAdminScript(portCmds.joined(separator: " && "))
                    if !portRes.output.isEmpty { self.appendLog(portRes.output) }
                    if !portRes.ok || !ShellHelper.isMacFuseInstalled() || ShellHelper.findBinary("ntfs-3g") == nil {
                        self.appendLog("ERROR: No se pudo completar la instalación con MacPorts. Si es la primera vez, prueba en Terminal: sudo /opt/local/bin/port -N selfupdate && sudo /opt/local/bin/port -N install macfuse ntfs-3g")
                        self.finishBusy()
                        return
                    }
                } else {
                    self.appendLog("macFUSE y ntfs-3g (MacPorts) ya están instalados.")
                }
            } else if ShellHelper.architecture() == "x86_64" {
                self.appendLog("En Mac Intel, Homebrew ya no ofrece soporte oficial. Abriendo Terminal para instalar MacPorts, macFUSE y ntfs-3g...")
                let scriptURL = fm.temporaryDirectory.appendingPathComponent("autontfs-setup-macports.sh")
                let setupScript = """
                #!/bin/bash
                set -e
                echo "=== AutoNTFS Mac: Instalación de MacPorts + macFUSE + ntfs-3g (Intel) ==="
                MACOS_MAJOR="$(sw_vers -productVersion | cut -d. -f1)"
                PKG_URL="$(curl -fsSL https://api.github.com/repos/macports/macports-base/releases/latest | grep -Eo "https://[^\\"]*-${MACOS_MAJOR}-[A-Za-z0-9_]+\\.pkg" | head -n 1)"
                if [[ -z "$PKG_URL" ]]; then
                  echo "ERROR: No se encontró paquete oficial de MacPorts para macOS ${MACOS_MAJOR}."
                  echo "Descárgalo manualmente en: https://github.com/macports/macports-base/releases"
                  exit 1
                fi
                echo "Descargando $PKG_URL..."
                curl -fL "$PKG_URL" -o /tmp/MacPorts.pkg
                echo "Instalando MacPorts (se pedirá tu contraseña de Mac)..."
                sudo installer -pkg /tmp/MacPorts.pkg -target /
                rm -f /tmp/MacPorts.pkg
                echo "Actualizando índice de MacPorts..."
                sudo /opt/local/bin/port -N selfupdate
                echo "Instalando macFUSE y ntfs-3g..."
                sudo /opt/local/bin/port -N install macfuse ntfs-3g
                if [[ ! -e /Library/Filesystems/macfuse.fs && -d /opt/local/Library/Filesystems/macfuse.fs ]]; then
                  sudo ln -s /opt/local/Library/Filesystems/macfuse.fs /Library/Filesystems/macfuse.fs
                fi
                echo ""
                echo "¡Listo! Vuelve a AutoNTFS Mac y pulsa 'Instalar / Reparar servicio'."
                """
                do {
                    try setupScript.write(to: scriptURL, atomically: true, encoding: .utf8)
                    try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)
                    DispatchQueue.main.async {
                        let cmd = "/bin/bash \(ShellHelper.shellQuote(scriptURL.path))"
                        let osa = "tell application \"Terminal\" to do script \"\(cmd.replacingOccurrences(of: "\"", with: "\\\""))\""
                        ShellHelper.run("/usr/bin/osascript", args: ["-e", osa])
                    }
                } catch {
                    self.appendLog("ERROR creando script temporal: \(error.localizedDescription)")
                }
                self.appendLog("Cuando termine la instalación en Terminal, vuelve a pulsar 'Instalar / Reparar servicio'.")
                self.finishBusy()
                return
            } else {
                self.appendLog("Homebrew no está instalado. Abriendo Terminal para instalar Homebrew, macFUSE y ntfs-3g...")
                DispatchQueue.main.async {
                    let cmd = "/bin/bash -c \"$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)\""
                    let osa = "tell application \"Terminal\" to do script \"\(cmd.replacingOccurrences(of: "\"", with: "\\\""))\""
                    ShellHelper.run("/usr/bin/osascript", args: ["-e", osa])
                }
                self.appendLog("Cuando termine la instalación de Homebrew en Terminal, vuelve a pulsar 'Instalar / Reparar servicio'.")
                self.finishBusy()
                return
            }

            // 3. Install LaunchDaemon with admin prompt
            self.appendLog("Instalando servicio del sistema (se pedirá tu contraseña de Mac)...")
            let quotedDaemonSrc = ShellHelper.shellQuote(daemonSrc)
            let quotedPlistSrc = ShellHelper.shellQuote(plistSrc)
            let adminCmd = [
                "mkdir -p /usr/local/libexec/autontfs",
                "cp \(quotedDaemonSrc) /usr/local/libexec/autontfs/autontfs-daemon.sh",
                "chown root:wheel /usr/local/libexec/autontfs/autontfs-daemon.sh",
                "chmod 755 /usr/local/libexec/autontfs/autontfs-daemon.sh",
                "cp \(quotedPlistSrc) /Library/LaunchDaemons/com.autontfs.automount.plist",
                "chown root:wheel /Library/LaunchDaemons/com.autontfs.automount.plist",
                "chmod 644 /Library/LaunchDaemons/com.autontfs.automount.plist",
                "touch /var/log/autontfs.log && chmod 644 /var/log/autontfs.log",
                "launchctl bootout system /Library/LaunchDaemons/com.autontfs.automount.plist 2>/dev/null || true",
                "launchctl bootstrap system /Library/LaunchDaemons/com.autontfs.automount.plist",
                "launchctl enable system/com.autontfs.automount",
                "/usr/local/libexec/autontfs/autontfs-daemon.sh || true"
            ].joined(separator: " && ")

            let res = ShellHelper.runAdminScript(adminCmd)
            if res.ok {
                self.appendLog("Servicio instalado y activado correctamente.")
                self.installLaunchAgent()
                if Bundle.main.bundlePath.hasPrefix("/Volumes/") {
                    self.appendLog("AVISO: Estás ejecutando AutoNTFS desde el DMG. Arrástralo a la carpeta Aplicaciones.")
                }
                self.appendLog("")
                self.appendLog("PASOS FINALES IMPORTANTES:")
                self.appendLog("1. Completa 'Acceso total al disco' (bash y ntfs-3g) y aprueba 'Benjamin Fleischer' en Privacidad y Seguridad si aparece.")
                self.appendLog("2. REINICIA tu Mac al terminar para que macFUSE y los permisos entren en vigor y el servicio comience a funcionar.")
                self.appendLog("3. Al conectar un disco NTFS, espera unos segundos (2-5 s): macOS lo monta primero en solo lectura y AutoNTFS lo remonta automáticamente en lectura/escritura.")
                self.finishBusy(showSuccessAlert: true)
            } else {
                self.appendLog("Error o cancelación al instalar servicio: \(res.output)")
                self.finishBusy()
            }
        }
    }

    private func installLaunchAgent() {
        let installedExec = "/Applications/AutoNTFS.app/Contents/MacOS/AutoNTFS"
        let appExec: String
        if FileManager.default.isExecutableFile(atPath: installedExec) {
            appExec = installedExec
        } else {
            appExec = Bundle.main.executablePath ?? installedExec
        }
        let agentDir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents")
        try? FileManager.default.createDirectory(at: agentDir, withIntermediateDirectories: true)
        let plistPath = agentDir.appendingPathComponent("com.autontfs.menubar.plist").path
        let plist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
          <key>Label</key>
          <string>com.autontfs.menubar</string>
          <key>ProgramArguments</key>
          <array>
            <string>\(appExec)</string>
          </array>
          <key>RunAtLoad</key>
          <true/>
        </dict>
        </plist>
        """
        try? plist.write(toFile: plistPath, atomically: true, encoding: .utf8)
    }

    @objc private func runUninstall() {
        let alert = NSAlert()
        alert.messageText = "¿Desinstalar AutoNTFS Mac?"
        alert.informativeText = "Se detendrá y eliminará el servicio automático de montaje NTFS. Los discos volverán al comportamiento estándar de macOS."
        alert.addButton(withTitle: "Desinstalar")
        alert.addButton(withTitle: "Cancelar")
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        let adminCmd = [
            "launchctl bootout system /Library/LaunchDaemons/com.autontfs.automount.plist 2>/dev/null || true",
            "rm -f /Library/LaunchDaemons/com.autontfs.automount.plist",
            "rm -rf /usr/local/libexec/autontfs",
            "rm -f /var/log/autontfs.log /var/log/autontfs.log.old"
        ].joined(separator: " && ")

        let res = ShellHelper.runAdminScript(adminCmd)
        let agentPlist = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/com.autontfs.menubar.plist").path
        _ = ShellHelper.run("/bin/launchctl", args: ["bootout", "gui/\(getuid())", agentPlist])
        try? FileManager.default.removeItem(atPath: agentPlist)

        if res.ok {
            appendLog("Servicio AutoNTFS desinstalado.")
        } else {
            appendLog("Error al desinstalar: \(res.output)")
        }
        refreshStatus()
    }

    @objc private func openPrivacy() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func openFullDiskAccess() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func revealBinaries() {
        var urls: [URL] = [URL(fileURLWithPath: "/bin/bash")]
        if let ntfs3g = ShellHelper.findBinary("ntfs-3g") {
            urls.append(URL(fileURLWithPath: ntfs3g))
        }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    @objc private func closeAssistant() {
        close()
    }

    private func presentInstallSuccessAlert() {
        guard let win = window else { return }
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "¡Todo está OK! Solo falta reiniciar tu Mac"
        alert.informativeText = """
        macFUSE, ntfs-3g y el servicio automático están instalados correctamente.

        1. Si aún no lo has hecho, completa los permisos de la ventana (Privacidad y Seguridad / Acceso total al disco).
        2. Reinicia tu Mac para que macFUSE y los permisos entren en vigor y el servicio comience a funcionar.
        3. Después, al conectar un disco NTFS, espera unos segundos (2-5 s) para que se remonte en lectura/escritura.

        Cuando hayas terminado con los permisos, ya puedes cerrar este asistente (el servicio seguirá activo en segundo plano).
        """
        alert.addButton(withTitle: "Cerrar asistente")
        alert.addButton(withTitle: "Seguir aquí (completar permisos)")
        alert.beginSheetModal(for: win) { [weak self] response in
            if response == .alertFirstButtonReturn {
                self?.close()
            }
        }
    }

    private func finishBusy(showSuccessAlert: Bool = false) {
        DispatchQueue.main.async {
            self.isBusy = false
            self.installButton.isEnabled = true
            self.refreshStatus()
            if showSuccessAlert {
                self.presentInstallSuccessAlert()
            }
        }
    }
}

// MARK: - Menu Bar Delegate

final class AutoNTFSAppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var refreshTimer: Timer?
    private var setupController: SetupWindowController?
    private let pauseFlagPath = "/usr/local/libexec/autontfs/.paused"
    private let logFilePath = "/var/log/autontfs.log"

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "externaldrive.fill", accessibilityDescription: "AutoNTFS")
            button.toolTip = "AutoNTFS Mac"
        }

        rebuildMenu()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { [weak self] _ in
            self?.rebuildMenu()
        }

        // Si el servicio aún no está instalado, abrir el asistente automáticamente
        if !FileManager.default.fileExists(atPath: "/Library/LaunchDaemons/com.autontfs.automount.plist") {
            openSetupWindow()
        }
    }

    private func detectNtfsVolumes() -> [NtfsVolume] {
        let res = ShellHelper.run("/sbin/mount")
        guard res.code == 0 else { return [] }

        var volumes: [NtfsVolume] = []
        for line in res.out.components(separatedBy: .newlines) {
            guard line.hasPrefix("/dev/disk"),
                  let onRange = line.range(of: " on "),
                  let parenRange = line.range(of: " (", options: .backwards) else {
                continue
            }
            let device = String(line[..<onRange.lowerBound])
            let mountPoint = String(line[onRange.upperBound..<parenRange.lowerBound])
            let options = String(line[parenRange.upperBound...])

            guard mountPoint.hasPrefix("/Volumes/") else { continue }
            let name = URL(fileURLWithPath: mountPoint).lastPathComponent

            if options.contains("macfuse") {
                volumes.append(NtfsVolume(device: device, mountPoint: mountPoint, name: name, isWritable: true))
            } else if options.hasPrefix("ntfs,") {
                volumes.append(NtfsVolume(device: device, mountPoint: mountPoint, name: name, isWritable: false))
            }
        }
        return volumes
    }

    private func rebuildMenu() {
        let menu = NSMenu()
        let isInstalled = FileManager.default.fileExists(atPath: "/Library/LaunchDaemons/com.autontfs.automount.plist")
        let isPaused = FileManager.default.fileExists(atPath: pauseFlagPath)

        let headerTitle: String
        if !isInstalled {
            headerTitle = "AutoNTFS — Pendiente de instalar"
        } else if isPaused {
            headerTitle = "AutoNTFS — Pausado"
        } else {
            headerTitle = "AutoNTFS — Activo en segundo plano"
        }

        let headerItem = NSMenuItem(title: headerTitle, action: nil, keyEquivalent: "")
        headerItem.isEnabled = false
        menu.addItem(headerItem)
        menu.addItem(.separator())

        let volumes = detectNtfsVolumes()
        if volumes.isEmpty {
            let empty = NSMenuItem(title: "No hay discos NTFS conectados", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        } else {
            for vol in volumes {
                let modeLabel = vol.isWritable ? "Lectura/Escritura" : "Solo lectura"
                let volItem = NSMenuItem(title: "\(vol.name)  —  \(modeLabel)", action: nil, keyEquivalent: "")
                let sub = NSMenu()

                let openItem = NSMenuItem(title: "Abrir en Finder", action: #selector(openVolume(_:)), keyEquivalent: "")
                openItem.representedObject = vol.mountPoint
                openItem.target = self
                sub.addItem(openItem)

                let ejectItem = NSMenuItem(title: "Expulsar con seguridad", action: #selector(ejectVolume(_:)), keyEquivalent: "")
                ejectItem.representedObject = vol.device
                ejectItem.target = self
                sub.addItem(ejectItem)

                volItem.submenu = sub
                menu.addItem(volItem)
            }
        }

        menu.addItem(.separator())

        let setupItem = NSMenuItem(title: "Asistente de instalación y estado...", action: #selector(openSetupWindow), keyEquivalent: "i")
        setupItem.target = self
        menu.addItem(setupItem)

        let refreshItem = NSMenuItem(title: "Actualizar lista de discos", action: #selector(manualRefresh), keyEquivalent: "r")
        refreshItem.target = self
        menu.addItem(refreshItem)

        let logItem = NSMenuItem(title: "Ver registro de actividad", action: #selector(openLog), keyEquivalent: "l")
        logItem.target = self
        menu.addItem(logItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Cerrar icono (el montaje sigue activo)", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    @objc private func openSetupWindow() {
        if setupController == nil {
            setupController = SetupWindowController()
        }
        setupController?.refreshStatus()
        setupController?.showWindow(nil)
        setupController?.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func openVolume(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String else { return }
        NSWorkspace.shared.open(URL(fileURLWithPath: path))
    }

    @objc private func ejectVolume(_ sender: NSMenuItem) {
        guard let device = sender.representedObject as? String else { return }
        _ = ShellHelper.run("/usr/sbin/diskutil", args: ["eject", device])
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            self?.rebuildMenu()
        }
    }

    @objc private func manualRefresh() {
        rebuildMenu()
    }

    @objc private func openLog() {
        if FileManager.default.fileExists(atPath: logFilePath) {
            NSWorkspace.shared.open(URL(fileURLWithPath: logFilePath))
        }
    }

    @objc private func quitApp() {
        NSApplication.shared.terminate(nil)
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AutoNTFSAppDelegate()
app.delegate = delegate
app.run()
