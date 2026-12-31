import AppKit
import CoreGraphics

/// Status-bar glyph drawn programmatically (no asset files): three stacked server
/// units, each with a punched "activity light". Rendered as a template image so
/// macOS tints it correctly for light/dark menu bars.
///
/// An optional server-count badge is drawn into the top-right corner as a filled
/// bubble with the count punched out. Because the glyph is a template image, the
/// badge is drawn in the *same* tint color as the glyph: macOS tints every opaque
/// pixel of a template image, so a two-color badge (dark circle + light digits)
/// would collapse into a single blob. The digits are punched out of the bubble
/// (transparent), so they get tinted by macOS like the rest of the glyph and stay
/// legible on any menu-bar background.
enum StatusIcon {
    /// Draws the server-rack glyph at the given size (18 = menu bar, 64 = About popup).
    /// - Parameters:
    ///   - size: canvas size in points (18 = menu bar).
    ///   - template: when true, the image is tinted by macOS (menu-bar look).
    ///   - badge: when non-nil and > 0, a small filled bubble with the count is
    ///     drawn in the top-right corner, tinted like the glyph itself.
    static func make(size: CGFloat = 18, template: Bool = true, badge: Int? = nil) -> NSImage {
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

            // Server-count badge: filled bubble in the top-right corner.
            if let count = badge, count > 0 {
                let text = "\(count)"
                let twoDigit = text.count >= 2
                // Bubble diameter in design units: single digit ≈ 8.4, two digits ≈ 9.6.
                let diameter: CGFloat = twoDigit ? 9.6 : 8.4
                // Bubble sits just inside the top-right corner, slightly overlapping
                // the glyph. Both share the template tint color, so the overlap reads
                // as the badge connected to the icon (iStat-menu style).
                let bubbleRect = NSRect(x: size - diameter * s - 0.2 * s,
                                        y: size - diameter * s - 0.2 * s,
                                        width: diameter * s,
                                        height: diameter * s)

                // 1. Filled bubble.
                let bubble = NSBezierPath(ovalIn: bubbleRect)
                NSColor.black.setFill()
                bubble.fill()

                // 2. Punch the count out of the bubble: render the digits as white
                //    text on black into a mask bitmap, then clear every canvas pixel
                //    where the mask is white. The digits stay transparent, so macOS
                //    tints them like the rest of the glyph.
                let fontSize = (twoDigit ? 5.4 : 6.4) * s
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .bold),
                    .foregroundColor: NSColor.white,
                ]
                let attr = NSAttributedString(string: text, attributes: attrs)
                let textSize = attr.size()
                let textOrigin = NSPoint(x: bubbleRect.midX - textSize.width / 2,
                                         y: bubbleRect.midY - textSize.height / 2)

                let w = Int(size), h = Int(size)
                let maskRep = NSBitmapImageRep(bitmapDataPlanes: nil,
                                               pixelsWide: w, pixelsHigh: h,
                                               bitsPerSample: 8, samplesPerPixel: 4,
                                               hasAlpha: true, isPlanar: false,
                                               colorSpaceName: .deviceRGB,
                                               bytesPerRow: 0, bitsPerPixel: 0)!
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: maskRep)
                NSColor.black.setFill()
                NSRect(x: 0, y: 0, width: size, height: size).fill()
                attr.draw(at: textOrigin)
                NSGraphicsContext.restoreGraphicsState()

                let data = maskRep.bitmapData!
                let bpr = maskRep.bytesPerRow
                if let cg = NSGraphicsContext.current?.cgContext {
                    cg.saveGState()
                    cg.setBlendMode(.clear)
                    for y in 0..<h {
                        // The mask bitmap is drawn flipped inside the handler, so
                        // row y of the bitmap corresponds to canvas row h-1-y.
                        let canvasY = h - 1 - y
                        for x in 0..<w where data[y * bpr + x * 4] > 128 {
                            cg.fill(CGRect(x: x, y: canvasY, width: 1, height: 1))
                        }
                    }
                    cg.restoreGState()
                }
            }

            return true
        }
        image.isTemplate = template
        return image
    }
}
