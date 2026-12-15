import AppKit

/// Draws the Claude spark frames (ClaudeSparkFrames.swift) in a given color.
///
/// Each frame is an alpha mask. Tinting paints the color through the mask with `.destinationIn`,
/// which must happen in its own bitmap or it would erase whatever is already drawn behind it
/// (the label text). Tinted frames are cached per frame and resolved color, so the 8 fps
/// animation only blits cached bitmaps.
enum SparkIcon {
    static let frames: [NSImage] = claudeSparkFramePNGs.compactMap {
        Data(base64Encoded: $0).flatMap(NSImage.init(data:))
    }
    static var isAvailable: Bool { !frames.isEmpty }

    private static var cache: [String: NSImage] = [:]

    /// `color` may be dynamic (e.g. NSColor.textColor): it is resolved against the current
    /// drawing appearance, so call this from inside a drawing handler.
    static func draw(frame: Int, color: NSColor, in rect: NSRect) {
        guard isAvailable else { return }
        let i = ((frame % frames.count) + frames.count) % frames.count
        let c = color.usingColorSpace(.sRGB) ?? color
        let key = String(format: "%d|%.3f|%.3f|%.3f|%.3f|%.0f", i, c.redComponent, c.greenComponent,
                         c.blueComponent, c.alphaComponent, rect.width)
        let img: NSImage
        if let hit = cache[key] {
            img = hit
        } else {
            img = tinted(frames[i], color: c, size: rect.size)
            cache[key] = img
        }
        img.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
    }

    private static func tinted(_ mask: NSImage, color: NSColor, size: NSSize) -> NSImage {
        let scale: CGFloat = 2
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil,
                                         pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return mask }
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let rect = NSRect(origin: .zero, size: size)
        color.setFill()
        rect.fill()
        mask.draw(in: rect, from: .zero, operation: .destinationIn, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        let out = NSImage(size: size)
        out.addRepresentation(rep)
        return out
    }
}
