import Foundation

// MARK: - Server type

enum ServerType: String, CaseIterable {
    case node, python, nginx, apache, mysql, postgres, redis, ruby, php, deno, bun, java, docker, unknown

    var displayName: String {
        switch self {
        case .node:     return "Node.js"
        case .python:   return "Python"
        case .nginx:    return "Nginx"
        case .apache:   return "Apache"
        case .mysql:    return "MySQL"
        case .postgres: return "PostgreSQL"
        case .redis:    return "Redis"
        case .ruby:     return "Ruby"
        case .php:      return "PHP"
        case .deno:     return "Deno"
        case .bun:      return "Bun"
        case .java:     return "Java"
        case .docker:   return "Docker"
        case .unknown:  return "Server"
        }
    }

    /// Display order: Node, Python, Apache, Nginx, MySQL, then everything else.
    var sortOrder: Int {
        switch self {
        case .node:     return 0
        case .python:   return 1
        case .apache:   return 2
        case .nginx:    return 3
        case .mysql:    return 4
        default:        return 5
        }
    }

    /// Bundled icon file: the 32x32 PNG rasterized from the per-type SVG at
    /// build time (scripts/make_icons.swift). Types without a dedicated icon
    /// fall back to the generic server icon; SF Symbols are only a last
    /// resort if the generic file is missing from the bundle.
    var iconName: String {
        switch self {
        case .node:     return "nodejs-icon-svgrepo-com.png"
        case .python:   return "python-svgrepo-com.png"
        case .apache:   return "apache-svgrepo-com.png"
        case .nginx:    return "nginx-svgrepo-com.png"
        case .mysql, .postgres, .redis: return "database-svgrepo-com.png"
        case .bun:      return "bun.png"
        case .deno:     return "Deno_Logo_2024.png"
        case .java:     return "java-svgrepo-com.png"
        case .ruby, .php, .docker, .unknown: return "server-svgrepo-com.png"
        }
    }

    /// SF Symbol name used as the vector icon fallback in the menu.
    var symbolName: String {
        switch self {
        case .node:     return "chevron.left.forwardslash.chevron.right"
        case .python:   return "terminal"
        case .nginx:    return "globe"
        case .apache:   return "globe.central.south.asia"
        case .mysql:    return "cylinder.split.1x2"
        case .postgres: return "cylinder.split.1x2"
        case .redis:    return "bolt.horizontal"
        case .ruby:     return "seal"
        case .php:      return "c.circle"
        case .deno:     return "tortoise.fill"
        case .bun:      return "hare.fill"
        case .java:     return "cup.and.saucer.fill"
        case .docker:   return "shippingbox"
        case .unknown:  return "circle.fill"
        }
    }

    /// Classify from the full command line (interpreter + script name).
    static func classify(command: String) -> ServerType {
        let c = command.lowercased()
        func has(_ s: String) -> Bool { c.contains(s) }
        if has("node") || has("vite") || has("next") || has("nuxt") || has("npm") || has("yarn") || has("pnpm") || has("tsx") || has("ts-node") { return .node }
        if has("python") || has("uvicorn") || has("gunicorn") || has("flask") || has("django") || has("fastapi") || has("hypercorn") { return .python }
        if has("nginx") { return .nginx }
        if has("apache") || has("httpd") { return .apache }
        if has("mysqld") || has("mariadbd") { return .mysql }
        if has("postgres") { return .postgres }
        if has("redis") { return .redis }
        if has("ruby") || has("rails") || has("puma") { return .ruby }
        if has("php") { return .php }
        if has("deno") { return .deno }
        if has("bun") { return .bun }
        if has("java") || has("jvm") { return .java }
        if has("docker") || has("containerd") { return .docker }
        return .unknown
    }
}

// MARK: - Model

struct ServerInfo {
    let pid: Int32
    let ports: [Int]
    let processName: String
    let command: String
    let type: ServerType
    let cpuPercent: Double
    let memoryBytes: Int64

    var primaryPort: Int { ports.first ?? 0 }

    func url(port: Int? = nil) -> URL {
        URL(string: "http://localhost:\(port ?? primaryPort)")!
    }

    var memoryString: String {
        let mb = Double(memoryBytes) / 1_048_576
        if mb >= 1024 { return String(format: "%.1f GB", mb / 1024) }
        if mb >= 1 { return String(format: "%.0f MB", mb) }
        return String(format: "%.0f KB", Double(memoryBytes) / 1024)
    }

    var cpuString: String { String(format: "%.1f%%", cpuPercent) }
}

// MARK: - Scanner

/// Detects listening TCP servers via lsof, then enriches with ps (CPU, RSS, command line).
/// Two short-lived subprocess calls per refresh — deliberately cheap so the app stays light.
final class ServerScanner {

    func scan() -> [ServerInfo] {
        var portsByPid: [Int32: Set<Int>] = [:]
        var namesByPid: [Int32: String] = [:]

        if let out = run("/usr/sbin/lsof", ["-nP", "-iTCP", "-sTCP:LISTEN"]) {
            for line in out.split(separator: "\n").dropFirst() { // drop header
                let f = line.split(separator: " ", omittingEmptySubsequences: true)
                guard f.count >= 9, let pid = Int32(f[1]) else { continue }
                // NAME is column 9; lsof appends " (LISTEN)" which shifts the last field.
                let name = String(f[8])                      // e.g. *:3000, 127.0.0.1:5173, [::1]:8080
                guard let colon = name.lastIndex(of: ":") else { continue }
                guard let port = Int(name[name.index(after: colon)...]) else { continue }
                // Skip kernel/placeholder and our own process.
                if pid <= 1 || pid == ProcessInfo.processInfo.processIdentifier { continue }
                portsByPid[pid, default: []].insert(port)
                namesByPid[pid] = String(f[0])
            }
        }
        if portsByPid.isEmpty { return [] }

        // One ps call for all PIDs: pid, cpu%, rss(KB), ppid, command line.
        var stats: [Int32: (cpu: Double, rssKB: Int, ppid: Int32, command: String)] = [:]
        let pidList = portsByPid.keys.map(String.init).joined(separator: ",")
        if let out = run("/bin/ps", ["-p", pidList, "-o", "pid=", "-o", "pcpu=", "-o", "rss=", "-o", "ppid=", "-o", "command="]) {
            for line in out.split(separator: "\n") {
                let f = line.split(separator: " ", maxSplits: 4, omittingEmptySubsequences: true)
                guard f.count >= 5, let pid = Int32(f[0]) else { continue }
                let cpu = Double(f[1]) ?? 0
                let rss = Int(f[2]) ?? 0
                let ppid = Int32(f[3]) ?? 0
                stats[pid] = (cpu, rss, ppid, String(f[4]))
            }
        }

        // Master/worker dedup: apache & nginx fork workers that inherit the same
        // listening socket, so lsof reports several PIDs per port. Drop any child
        // whose parent is also listening on a shared port — keep the master.
        var dropped = Set<Int32>()
        var changed = true
        while changed {
            changed = false
            for (child, childPorts) in portsByPid {
                if dropped.contains(child) { continue }
                for (parent, parentPorts) in portsByPid where parent != child && !dropped.contains(parent) {
                    if stats[child]?.ppid == parent && !Set(parentPorts).intersection(childPorts).isEmpty {
                        dropped.insert(child)
                        changed = true
                        break
                    }
                }
            }
        }

        var result: [ServerInfo] = []
        for (pid, ports) in portsByPid {
            if dropped.contains(pid) { continue }
            let stat = stats[pid]
            let command = stat?.command ?? namesByPid[pid] ?? "unknown"
            // Skip macOS system daemons (rapportd, ControlCenter, …) — they're noise,
            // not dev servers. User/app servers under /Applications stay visible.
            if command.hasPrefix("/usr/libexec/") || command.hasPrefix("/System/Library/") { continue }
            result.append(ServerInfo(
                pid: pid,
                ports: ports.sorted(),
                processName: namesByPid[pid] ?? "?",
                command: command,
                type: ServerType.classify(command: command),
                cpuPercent: stat?.cpu ?? 0,
                memoryBytes: Int64(stat?.rssKB ?? 0) * 1024
            ))
        }
        // Order: Node, Python, Apache, Nginx, MySQL, others; then by port.
        result.sort { ($0.type.sortOrder, $0.primaryPort, $0.pid) < ($1.type.sortOrder, $1.primaryPort, $1.pid) }
        return result
    }

    /// Run a binary and capture stdout. Returns nil on failure.
    private func run(_ path: String, _ args: [String]) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = args
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        do {
            try process.run()
        } catch {
            return nil
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(data: data, encoding: .utf8)
    }
}