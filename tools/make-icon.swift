// Draws the "Dock" app icon (sessions lined up at a dock, the orange dot is the one at work)
// and writes Resources/AppIcon.icns, plus docs/icon.png (README) and docs/social-preview.png (GitHub).
//
//   swift tools/make-icon.swift            # run from the repo root
//
// Geometry is in the design's 100×100 units (y down), the same as the icon options canvas.
import AppKit

let cream = NSColor(srgbRed: 0xF3 / 255.0, green: 0xEE / 255.0, blue: 0xE7 / 255.0, alpha: 1)
let ink = NSColor(srgbRed: 0x2A / 255.0, green: 0x25 / 255.0, blue: 0x22 / 255.0, alpha: 1)
let orange = NSColor(srgbRed: 0xE8 / 255.0, green: 0x82 / 255.0, blue: 0x5F / 255.0, alpha: 1)
let dockLine = NSColor(srgbRed: 0xCF / 255.0, green: 0xC5 / 255.0, blue: 0xB8 / 255.0, alpha: 1)

/// One square PNG of `pixels` px. Like Apple's macOS icons, the tile fills the central
/// 824/1024 of the canvas, leaving room around it.
func render(pixels: Int) -> Data {
    let size = CGFloat(pixels)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: size, height: size)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    let inset = size * 100 / 1024
    let u = (size - 2 * inset) / 100
    // Map design units (y down) to the bitmap (y up).
    func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSRect {
        NSRect(x: inset + x * u, y: size - inset - (y + h) * u, width: w * u, height: h * u)
    }
    func fill(_ rect: NSRect, radius: CGFloat, _ color: NSColor) {
        color.setFill()
        NSBezierPath(roundedRect: rect, xRadius: radius * u, yRadius: radius * u).fill()
    }

    let tile = NSBezierPath(roundedRect: r(0, 0, 100, 100), xRadius: 22.5 * u, yRadius: 22.5 * u)
    cream.setFill()
    tile.fill()
    // A hairline edge keeps the light tile from melting into light backgrounds.
    NSColor(white: 0, alpha: 0.08).setStroke()
    tile.lineWidth = max(1, 0.6 * u)
    tile.stroke()

    fill(r(22, 26, 40, 10), radius: 5, ink)
    fill(r(67, 25, 12, 12), radius: 6, orange)   // the session at work
    fill(r(22, 42, 54, 10), radius: 5, ink)
    fill(r(22, 58, 30, 10), radius: 5, ink)
    fill(r(16, 76, 68, 5), radius: 2.5, dockLine)

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let fm = FileManager.default
let iconset = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AppIcon.iconset")
try? fm.removeItem(at: iconset)
try! fm.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try! render(pixels: base).write(to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
    try! render(pixels: base * 2).write(to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
try! render(pixels: 1024).write(to: URL(fileURLWithPath: "Resources/AppIcon-1024.png"))
try! render(pixels: 256).write(to: URL(fileURLWithPath: "docs/icon.png"))   // README header

// GitHub social preview (1280×640): icon, name and tagline on the icon's cream.
func socialPreview() -> Data {
    let w = 1280, h = 640
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSColor(srgbRed: 0xFA / 255.0, green: 0xF7 / 255.0, blue: 0xF2 / 255.0, alpha: 1).setFill()
    NSRect(x: 0, y: 0, width: w, height: h).fill()
    let icon = NSImage(data: render(pixels: 1024))!
    icon.draw(in: NSRect(x: 96, y: 150, width: 340, height: 340))
    let title = NSAttributedString(string: "Agent Dock", attributes: [
        .font: NSFont.systemFont(ofSize: 96, weight: .bold), .foregroundColor: ink])
    title.draw(at: NSPoint(x: 476, y: 330))
    let tagline = NSAttributedString(string: "Claude Code’s live status and usage limits,\nright in your macOS menu bar.", attributes: [
        .font: NSFont.systemFont(ofSize: 38, weight: .regular),
        .foregroundColor: NSColor(srgbRed: 0x5A / 255.0, green: 0x52 / 255.0, blue: 0x4C / 255.0, alpha: 1)])
    tagline.draw(in: NSRect(x: 480, y: 190, width: 760, height: 120))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}
try! socialPreview().write(to: URL(fileURLWithPath: "docs/social-preview.png"))

let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", iconset.path, "-o", "Resources/AppIcon.icns"]
try! p.run()
p.waitUntilExit()
print(p.terminationStatus == 0 ? "Wrote Resources/AppIcon.icns, Resources/AppIcon-1024.png, docs/icon.png, docs/social-preview.png" : "iconutil failed")
