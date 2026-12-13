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
    static func run(_ launchPath: String, args: [String] = []) -> (code: Int32, out: String, err: String) {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: launchPath)
        task.arguments = args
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

    static func findBinary(_ name: String) -> String? {
        let dirs = ["/opt/homebrew/bin", "/opt/homebrew/sbin", "/usr/local/bin", "/usr/local/sbin"]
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
    private var logView: NSTextView!
    private var installButton: NSButton!
    private var revealButton: NSButton!
    private var isBusy = false

    convenience init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 620, height: 540),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "AutoNTFS Mac — Asistente de Instalación y Estado"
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
        statusBox.translatesAutoresizingMaskIntoConstraints = false
        let statusStack = NSStackView()
        statusStack.orientation = .vertical
        statusStack.alignment = .leading
        statusStack.spacing = 6
        statusStack.translatesAutoresizingMaskIntoConstraints = false
        statusBox.contentView = statusStack

        let keys = [
            ("brew", "Homebrew"),
            ("macfuse", "Controlador macFUSE"),
            ("ntfs3g", "Soporte NTFS-3G"),
            ("daemon", "Servicio automático (LaunchDaemon)")
        ]
        for (key, label) in keys {
            let row = NSTextField(labelWithString: "Comprobando \(label)...")
            row.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
            statusLabels[key] = row
            statusStack.addArrangedSubview(row)
        }
        root.addArrangedSubview(statusBox)
        statusBox.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true

        // Action buttons row 1 (Install / Uninstall / Refresh)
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

        row1.addArrangedSubview(installButton)
        row1.addArrangedSubview(refreshBtn)
        row1.addArrangedSubview(uninstallBtn)
        root.addArrangedSubview(row1)

        // Permissions helper box
        let permBox = NSBox()
        permBox.title = "Permisos necesarios en macOS (1 sola vez)"
        permBox.translatesAutoresizingMaskIntoConstraints = false
        let permStack = NSStackView()
        permStack.orientation = .vertical
        permStack.alignment = .leading
        permStack.spacing = 8
        permStack.translatesAutoresizingMaskIntoConstraints = false
        permBox.contentView = permStack

        let permHelp: String
        if arch == "arm64" {
            permHelp = "1. En Apple Silicon: asegúrate de tener 'Seguridad reducida' + extensiones de kernel permitidas en Recuperación.\n2. Si aparece 'Benjamin Fleischer' en Privacidad y Seguridad, pulsa Permitir y reinicia.\n3. En 'Acceso total al disco', arrastra bash y ntfs-3g usando los botones de abajo."
        } else {
            permHelp = "1. Si aparece 'Benjamin Fleischer' en Privacidad y Seguridad, pulsa Permitir y reinicia.\n2. En 'Acceso total al disco', arrastra bash y ntfs-3g usando los botones de abajo."
        }
        let permInfo = NSTextField(wrappingLabelWithString: permHelp)
        permInfo.font = NSFont.systemFont(ofSize: 12)
        permStack.addArrangedSubview(permInfo)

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
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false
        logView = NSTextView()
        logView.isEditable = false
        logView.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        scroll.documentView = logView
        root.addArrangedSubview(scroll)
        scroll.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
        scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 140).isActive = true
    }

    private func appendLog(_ text: String) {
        DispatchQueue.main.async {
            self.logView.string += text + "\n"
            self.logView.scrollToEndOfDocument(nil)
        }
    }

    @objc func refreshStatus() {
        let brewPath = ShellHelper.findBrew()
        statusLabels["brew"]?.stringValue = brewPath != nil ? "[OK] Homebrew: \(brewPath!)" : "[FALTA] Homebrew (se instalará en Terminal si falta)"

        let macfuseOK = FileManager.default.fileExists(atPath: "/Library/Filesystems/macfuse.fs")
        statusLabels["macfuse"]?.stringValue = macfuseOK ? "[OK] macFUSE instalado (/Library/Filesystems/macfuse.fs)" : "[FALTA] macFUSE no instalado"

        let ntfs3gPath = ShellHelper.findBinary("ntfs-3g")
        statusLabels["ntfs3g"]?.stringValue = ntfs3gPath != nil ? "[OK] ntfs-3g: \(ntfs3gPath!)" : "[FALTA] ntfs-3g no instalado"
        revealButton.isEnabled = (ntfs3gPath != nil)

        let daemonPlist = FileManager.default.fileExists(atPath: "/Library/LaunchDaemons/com.autontfs.automount.plist")
        let daemonScript = FileManager.default.fileExists(atPath: "/usr/local/libexec/autontfs/autontfs-daemon.sh")
        let launchRes = ShellHelper.run("/bin/launchctl", args: ["print", "system/com.autontfs.automount"])
        if daemonPlist && daemonScript && launchRes.code == 0 {
            statusLabels["daemon"]?.stringValue = "[OK] Servicio automático cargado y activo"
        } else if daemonPlist && daemonScript {
            statusLabels["daemon"]?.stringValue = "[AVISO] Archivos instalados, falta cargar LaunchDaemon"
        } else {
            statusLabels["daemon"]?.stringValue = "[PENDIENTE] Servicio automático no instalado"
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

            // 1. Check Homebrew
            guard let brew = ShellHelper.findBrew() else {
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

            // 2. Install macFUSE & ntfs-3g-mac if needed
            if !fm.fileExists(atPath: "/Library/Filesystems/macfuse.fs") {
                self.appendLog("Instalando macFUSE con Homebrew...")
                let r = ShellHelper.run(brew, args: ["install", "--cask", "macfuse"])
                if !r.out.isEmpty { self.appendLog(r.out) }
                if !r.err.isEmpty { self.appendLog(r.err) }
            } else {
                self.appendLog("macFUSE ya está instalado.")
            }

            if ShellHelper.findBinary("ntfs-3g") == nil {
                self.appendLog("Instalando gromgit/fuse/ntfs-3g-mac con Homebrew...")
                _ = ShellHelper.run(brew, args: ["tap", "gromgit/fuse"])
                let r = ShellHelper.run(brew, args: ["install", "gromgit/fuse/ntfs-3g-mac"])
                if !r.out.isEmpty { self.appendLog(r.out) }
                if !r.err.isEmpty { self.appendLog(r.err) }
            } else {
                self.appendLog("ntfs-3g-mac ya está instalado.")
            }

            // 3. Install LaunchDaemon with admin prompt
            self.appendLog("Instalando servicio del sistema (se pedirá tu contraseña de Mac)...")
            let adminCmd = [
                "mkdir -p /usr/local/libexec/autontfs",
                "cp '\(daemonSrc)' /usr/local/libexec/autontfs/autontfs-daemon.sh",
                "chown root:wheel /usr/local/libexec/autontfs/autontfs-daemon.sh",
                "chmod 755 /usr/local/libexec/autontfs/autontfs-daemon.sh",
                "cp '\(plistSrc)' /Library/LaunchDaemons/com.autontfs.automount.plist",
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
                self.appendLog("Recuerda completar el paso de 'Acceso total al disco' (bash y ntfs-3g) si aún no lo hiciste.")
            } else {
                self.appendLog("Error o cancelación al instalar servicio: \(res.output)")
            }

            self.finishBusy()
        }
    }

    private func installLaunchAgent() {
        let appExec = Bundle.main.executablePath ?? "/Applications/AutoNTFS.app/Contents/MacOS/AutoNTFS"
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

    private func finishBusy() {
        DispatchQueue.main.async {
            self.isBusy = false
            self.installButton.isEnabled = true
            self.refreshStatus()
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
