import AppKit

/// Status-bar glyph drawn programmatically (no asset files): three stacked server
/// units, each with a punched "activity light". Rendered as a template image so
/// macOS tints it correctly for light/dark menu bars.
///
/// The server count is shown as the status item's title next to the glyph (see
/// AppDelegate) rather than drawn into the image: the menu bar tints the title
/// like the glyph, so the digits stay crisp and legible at true menu-bar size
/// on any background, and there is no limit on how large they can be.
enum StatusIcon {
    /// Draws the server-rack glyph at the given size (18 = menu bar, 64 = About popup).
    /// - Parameters:
    ///   - size: canvas size in points (18 = menu bar).
    ///   - template: when true, the image is tinted by macOS (menu-bar look).
    static func make(size: CGFloat = 18, template: Bool = true) -> NSImage {
        let s = size / 18 // scale factor vs. the design grid
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { _ in
            NSColor.black.setFill()
            let barHeight: CGFloat = 3.6 * s
            let ys: [CGFloat] = [12.4, 7.2, 2.0].map { $0 * s }
            for y in ys {
                let path = NSBezierPath()
                path.appendRoundedRect(NSRect(x: 2 * s, y: y, width: 14 * s, height: barHeight),
                                       xRadius: 1.2 * s, yRadius: 1.2 * s)
                // Activity light on the right, punched out via even-odd winding.
                let dot = NSBezierPath(ovalIn: NSRect(x: 12.6 * s, y: y + barHeight / 2 - 0.7 * s,
                                                      width: 1.4 * s, height: 1.4 * s))
                path.append(dot)
                path.windingRule = .evenOdd
                path.fill()
            }
            return true
        }
        image.isTemplate = template
        return image
    }
}
