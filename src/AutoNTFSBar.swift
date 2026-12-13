import Cocoa

final class AutoNTFSBarDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var refreshTimer: Timer?
    private let pauseFlagPath = "/usr/local/libexec/autontfs/.paused"
    private let daemonScriptPath = "/usr/local/libexec/autontfs/autontfs-daemon.sh"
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
    }

    private struct NtfsVolume {
        let device: String
        let mountPoint: String
        let name: String
        let isWritable: Bool
    }

    private func detectNtfsVolumes() -> [NtfsVolume] {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/sbin/mount")
        let pipe = Pipe()
        task.standardOutput = pipe
        do {
            try task.run()
            task.waitUntilExit()
        } catch {
            return []
        }

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        guard let output = String(data: data, encoding: .utf8) else { return [] }

        var volumes: [NtfsVolume] = []
        let lines = output.components(separatedBy: .newlines)

        for line in lines {
            guard line.hasPrefix("/dev/disk"), let onRange = line.range(of: " on "), let parenRange = line.range(of: " (", options: .backwards) else {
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
        let isPaused = FileManager.default.fileExists(atPath: pauseFlagPath)

        let headerTitle = isPaused ? "AutoNTFS — Pausado" : "AutoNTFS — Activo en segundo plano"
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

    @objc private func openVolume(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String else { return }
        NSWorkspace.shared.open(URL(fileURLWithPath: path))
    }

    @objc private func ejectVolume(_ sender: NSMenuItem) {
        guard let device = sender.representedObject as? String else { return }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/diskutil")
        task.arguments = ["eject", device]
        try? task.run()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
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
let delegate = AutoNTFSBarDelegate()
app.delegate = delegate
app.run()
