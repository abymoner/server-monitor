import AppKit
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let menu = NSMenu()
    private let scanner = ServerScanner()

    // Page-title cache (port → title + fetch time). Titles are fetched lazily
    // when the menu opens, for HTTP-serving types only.
    private struct CachedTitle { let title: String; let date: Date }
    private var titleCache: [Int: CachedTitle] = [:]
    private let titleTTL: TimeInterval = 60

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        menu.delegate = self
        rebuildMenu()
        statusItem.menu = menu
    }

    // Rebuild only when the menu opens — keeps the app idle-cheap and stable while a menu is open.
    func menuWillOpen(_ menu: NSMenu) { rebuildMenu() }

    // MARK: - Menu

    private func rebuildMenu() {
        let servers = scanner.scan()
        if let button = statusItem.button {
            button.image = StatusIcon.make()
            button.imagePosition = .imageLeading
            if servers.isEmpty {
                button.title = ""
            } else {
                // The count sits in the status item title next to the glyph, the
                // way the reference menu-bar apps show numeric status: large bold
                // digits that the menu bar tints, always legible on light/dark bars.
                button.title = " \(servers.count)"
                button.font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
            }
        }
        menu.removeAllItems()

        // Header
        let header = NSMenuItem(title: servers.isEmpty
                                ? "Server Monitor — no servers running"
                                : "Server Monitor — \(servers.count) server\(servers.count == 1 ? "" : "s") running",
                                action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(.separator())

        if servers.isEmpty {
            let empty = NSMenuItem(title: "No listening servers found", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        } else {
            for server in servers {
                menu.addItem(serverItem(for: server))
            }
        }

        menu.addItem(.separator())

        // Launch at login
        let launchItem = NSMenuItem(title: "Launch at Login", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        launchItem.target = self
        if #available(macOS 13.0, *) {
            launchItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
        } else {
            launchItem.isEnabled = false
        }
        menu.addItem(launchItem)

        let refresh = NSMenuItem(title: "Refresh Now", action: #selector(refreshNow), keyEquivalent: "r")
        refresh.target = self
        menu.addItem(refresh)

        let about = NSMenuItem(title: "About Server Monitor", action: #selector(showAbout), keyEquivalent: "")
        about.target = self
        menu.addItem(about)

        let quit = NSMenuItem(title: "Quit Server Monitor", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
    }

    private func serverItem(for server: ServerInfo) -> NSMenuItem {
        let item = NSMenuItem()

        // Icon: bundled PNG (rasterized from the per-type SVG at build time,
        // 32x32 for crisp 16pt rows), generic server icon for types without a
        // dedicated SVG. SF Symbol only as a last resort if the file is
        // missing from the bundle. The PNG has a real bitmap rep, so menu
        // drawing always renders it (an SVG-only NSImage can render blank).
        let iconFile = NSString(string: server.type.iconName)
        if let url = Bundle.main.url(forResource: iconFile.deletingPathExtension,
                                     withExtension: iconFile.pathExtension),
           let icon = NSImage(contentsOf: url) {
            icon.size = NSSize(width: 16, height: 16)
            item.image = icon
        } else {
            let config = NSImage.SymbolConfiguration(pointSize: 12, weight: .regular)
            if let image = NSImage(systemSymbolName: server.type.symbolName, accessibilityDescription: server.type.displayName)?
                .withSymbolConfiguration(config) {
                item.image = image
            }
        }

        // Title: bold type · URL:port — CPU · RAM
        let ports = server.ports.map { "localhost:\($0)" }.joined(separator: ", ")
        let title = NSMutableAttributedString(
            string: "\(server.type.displayName) · \(ports)",
            attributes: [.font: NSFont.boldSystemFont(ofSize: 13)])
        title.append(NSAttributedString(
            string: "   CPU \(server.cpuString) · RAM \(server.memoryString)",
            attributes: [.font: NSFont.menuFont(ofSize: 0), .foregroundColor: NSColor.secondaryLabelColor]))
        item.attributedTitle = title

        // Submenu with actions
        let submenu = NSMenu()

        // Page title (fetched on demand for HTTP-serving types)
        if let pageItem = pageTitleItem(for: server) {
            submenu.addItem(pageItem)
            submenu.addItem(.separator())
        }

        let cmd = NSMenuItem(title: truncate(server.command, 70), action: nil, keyEquivalent: "")
        cmd.isEnabled = false
        submenu.addItem(cmd)
        submenu.addItem(.separator())

        for port in server.ports {
            let open = NSMenuItem(title: "Open localhost:\(port) in Browser",
                                  action: #selector(openInBrowser(_:)), keyEquivalent: "")
            open.target = self
            open.representedObject = port
            submenu.addItem(open)
        }

        let kill = NSMenuItem(title: "Kill Server (PID \(server.pid))",
                              action: #selector(killServer(_:)), keyEquivalent: "")
        kill.target = self
        kill.representedObject = NSNumber(value: server.pid)
        submenu.addItem(kill)

        item.submenu = submenu
        return item
    }

    // MARK: - Actions

    @objc private func openInBrowser(_ sender: NSMenuItem) {
        guard let port = sender.representedObject as? Int else { return }
        NSWorkspace.shared.open(URL(string: "http://localhost:\(port)")!)
    }

    @objc private func killServer(_ sender: NSMenuItem) {
        guard let pid = sender.representedObject as? NSNumber else { return }
        let target = pid.int32Value

        // Confirmation prompt (required by spec). Bring app forward so the alert is visible
        // even though it has no Dock icon / window.
        let alert = NSAlert()
        alert.messageText = "Kill server on PID \(target)?"
        alert.informativeText = "This will terminate the process. Unsaved work may be lost."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Kill")
        alert.addButton(withTitle: "Cancel")

        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()
        NSApp.setActivationPolicy(.accessory) // stay out of the Dock afterwards
        guard response == .alertFirstButtonReturn else { return }

        terminate(pid: target)
    }

    private func terminate(pid: Int32) {
        // Graceful first, force after 2.5 s if still alive.
        kill(pid, SIGTERM)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            if kill(pid, 0) == 0 {
                kill(pid, SIGKILL)
            }
        }
        // Refresh so the list updates promptly.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.rebuildMenu() }
    }

    @objc private func refreshNow() { rebuildMenu() }

    @objc private func showAbout() {
        let alert = NSAlert()
        alert.messageText = "Server Monitor"
        alert.informativeText = "Simple app to monitor running servers on your Mac\nAbym — 2026 — Version 1.0"
        alert.alertStyle = .informational
        if let url = Bundle.main.url(forResource: "ServerMonitor", withExtension: "icns"),
           let icon = NSImage(contentsOf: url) {
            alert.icon = icon
        }
        alert.addButton(withTitle: "GitHub Repository")
        alert.addButton(withTitle: "Close")
        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()
        NSApp.setActivationPolicy(.accessory)
        if response == .alertFirstButtonReturn {
            NSWorkspace.shared.open(URL(string: "https://github.com/abymoner/server-monitor")!)
        }
    }

    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func toggleLaunchAtLogin() {
        guard #available(macOS 13.0, *) else { return }
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
            } else {
                try service.register()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Could not change Launch at Login"
            alert.informativeText = error.localizedDescription
            alert.alertStyle = .warning
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
            NSApp.setActivationPolicy(.accessory)
        }
    }

    private func truncate(_ text: String, _ max: Int) -> String {
        text.count <= max ? text : String(text.prefix(max - 1)) + "…"
    }

    // MARK: - Page titles

    /// Types we try to fetch an HTML page title for.
    private static let pageTitleTypes: Set<ServerType> = [.node, .python, .apache, .nginx]

    private func pageTitleItem(for server: ServerInfo) -> NSMenuItem? {
        guard Self.pageTitleTypes.contains(server.type) else { return nil }
        let port = server.primaryPort

        let item = NSMenuItem()
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.menuFont(ofSize: 0),
            .foregroundColor: NSColor.secondaryLabelColor
        ]

        if let cached = titleCache[port], Date().timeIntervalSince(cached.date) < titleTTL {
            item.attributedTitle = NSAttributedString(string: "Page: \(cached.title)", attributes: attrs)
            return item
        }

        item.attributedTitle = NSAttributedString(string: "Page: fetching…", attributes: attrs)
        fetchPageTitle(port: port) { title in
            DispatchQueue.main.async {
                if let title {
                    self.titleCache[port] = CachedTitle(title: title, date: Date())
                    item.attributedTitle = NSAttributedString(string: "Page: \(title)", attributes: attrs)
                } else {
                    item.attributedTitle = NSAttributedString(string: "Page: (no title)", attributes: attrs)
                }
            }
        }
        return item
    }

    /// Fetch http://localhost:port and extract <title>. Completion gets nil on
    /// any failure (connection refused, non-HTTP, timeout).
    private func fetchPageTitle(port: Int, completion: @escaping (String?) -> Void) {
        guard let url = URL(string: "http://localhost:\(port)") else { completion(nil); return }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 2
        config.timeoutIntervalForResource = 3
        URLSession(configuration: config).dataTask(with: url) { data, _, error in
            guard error == nil, let data else { completion(nil); return }
            let html = String(data: data, encoding: .utf8)
                ?? String(data: data, encoding: .isoLatin1) ?? ""
            guard let regex = try? NSRegularExpression(pattern: "(?is)<title[^>]*>(.*?)</title>"),
                  let match = regex.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
                  let range = Range(match.range(at: 1), in: html) else {
                completion(nil)
                return
            }
            // Collapse all whitespace (titles often contain newlines) and cap length.
            let title = html[range]
                .components(separatedBy: CharacterSet.whitespacesAndNewlines)
                .filter { !$0.isEmpty }
                .joined(separator: " ")
            completion(title.isEmpty ? nil : self.truncate(title, 80))
        }.resume()
    }
}