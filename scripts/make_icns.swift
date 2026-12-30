// Rasterizes resources/server-svgrepo-com.svg into a .iconset for iconutil.
// Usage: make_icns <input.svg> <output.iconset-dir>
import AppKit

let args = CommandLine.arguments
guard args.count == 3 else {
    FileHandle.standardError.write("usage: make_icns <input.svg> <out.iconset>\n".data(using: .utf8)!)
    exit(1)
}
let svgURL = URL(fileURLWithPath: args[1])
let outDir = URL(fileURLWithPath: args[2])

guard let svg = NSImage(contentsOf: svgURL) else {
    FileHandle.standardError.write("could not load \(svgURL.path)\n".data(using: .utf8)!)
    exit(1)
}

try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

// Standard iconset layout (base size, scale) → icon_<base>x<base>[@2x].png
let specs: [(Int, Int)] = [
    (16, 1), (16, 2), (32, 1), (32, 2),
    (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2),
]

for (base, scale) in specs {
    let px = base * scale
    let image = NSImage(size: NSSize(width: px, height: px), flipped: false) { rect in
        svg.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1.0)
        return true
    }
    guard let tiff = image.tiffRepresentation,
          let rep = NSBitmapImageRep(data: tiff),
          let png = rep.representation(using: .png, properties: [:]) else {
        FileHandle.standardError.write("render failed at \(px)px\n".data(using: .utf8)!)
        exit(1)
    }
    let name = scale == 2 ? "icon_\(base)x\(base)@2x.png" : "icon_\(base)x\(base).png"
    try! png.write(to: outDir.appendingPathComponent(name))
}
print("iconset written to \(outDir.path)")