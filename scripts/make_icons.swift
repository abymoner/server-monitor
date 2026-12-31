// Rasterizes every per-type server SVG in resources/ into a 32x32 px PNG
// (crisp at the 16pt menu-row size on retina displays) and writes them next
// to the SVGs, e.g. python-svgrepo-com.svg → python-svgrepo-com.png.
// Usage: make_icons <resources-dir> [size-px]
import AppKit

let args = CommandLine.arguments
guard args.count >= 2 else {
    FileHandle.standardError.write("usage: make_icons <resources-dir> [size-px]\n".data(using: .utf8)!)
    exit(1)
}
let dir = URL(fileURLWithPath: args[1])
let size = args.count > 2 ? CGFloat(Double(args[2]) ?? 32) : 32

let svgs = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil))?
    .filter { $0.pathExtension.lowercased() == "svg" } ?? []
guard !svgs.isEmpty else {
    FileHandle.standardError.write("no SVG files found in \(dir.path)\n".data(using: .utf8)!)
    exit(1)
}

var written = 0
for svgURL in svgs.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
    guard let svg = NSImage(contentsOf: svgURL) else {
        FileHandle.standardError.write("could not load \(svgURL.lastPathComponent)\n".data(using: .utf8)!)
        exit(1)
    }
    // Draw the SVG into a bitmap-backed NSImage so the menu item's image has
    // a real bitmap rep (an SVG-only NSImage can render blank in menus).
    let raster = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
        svg.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1.0)
        return true
    }
    guard let tiff = raster.tiffRepresentation,
          let rep = NSBitmapImageRep(data: tiff),
          let png = rep.representation(using: .png, properties: [:]) else {
        FileHandle.standardError.write("rasterize failed for \(svgURL.lastPathComponent)\n".data(using: .utf8)!)
        exit(1)
    }
    let outName = svgURL.deletingPathExtension().lastPathComponent + ".png"
    try! png.write(to: dir.appendingPathComponent(outName))
    written += 1
    print("wrote \(outName) (\(Int(size))x\(Int(size)))")
}
print("\(written) icon(s) rasterized into \(dir.path)")
