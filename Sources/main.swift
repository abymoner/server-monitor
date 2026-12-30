import AppKit
import Foundation

// --scan: headless test mode. Prints detected servers and exits (no GUI needed).
if CommandLine.arguments.contains("--scan") {
    let servers = ServerScanner().scan()
    if servers.isEmpty {
        print("No listening servers found.")
    } else {
        func pad(_ s: String, _ width: Int) -> String {
            s.count >= width ? s : s + String(repeating: " ", count: width - s.count)
        }
        for s in servers {
            let ports = s.ports.map { String($0) }.joined(separator: ",")
            print("\(pad(s.type.displayName, 10)) \(pad("localhost:\(ports)", 24)) \(pad("pid \(s.pid)", 8))" +
                  " CPU \(pad(s.cpuString, 6)) RAM \(pad(s.memoryString, 8))  \(s.command)")
        }
        print("\(servers.count) server(s) detected.")
    }
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
// Accessory policy = no Dock icon, no menu bar app menu (belt & braces with LSUIElement).
app.setActivationPolicy(.accessory)
app.run()