import AppKit

/// The menu bar label as a single image: the orbit icon followed by text segments.
/// Drawn in a drawing handler with dynamic colors, so it follows the menu bar's light/dark look.
/// Icon color choice, as in claude-status-bar: the brand orange, or black/white following the menu bar.
enum IconColor: String, CaseIterable, Identifiable {
    case orange, system
    var id: String { rawValue }
    var title: String { self == .orange ? "Orange" : "System" }
}

enum LabelRenderer {
    enum IconMode: Equatable { case resting, working, permission }

    struct Segment: Equatable {
        var text: String
    }

    static let height: CGFloat = 18
    static var font: NSFont { Typography.menuBarFont }
    /// #d97757, Anthropic's "Orange" accent (the same value claude-status-bar uses).
    static let brandOrange = NSColor(srgbRed: 0.851, green: 0.467, blue: 0.341, alpha: 1)
    /// Awaiting-permission dot. Yellower than the brand orange so the two never look alike.
    static let amber = NSColor(srgbRed: 0.95, green: 0.73, blue: 0.18, alpha: 1)
    /// Frames per full revolution at the app's 8 fps animation tick (3 s per turn).
    static let framesPerTurn = 24

    /// Width of the label image for these segments, without drawing it.
    static func width(segments: [Segment]) -> CGFloat {
        let text = attributed(segments)
        return height + (text.length > 0 ? 4 + ceil(text.size().width) : 0)
    }

    private static func attributed(_ segments: [Segment]) -> NSAttributedString {
        let text = NSMutableAttributedString()
        for (i, seg) in segments.enumerated() {
            if i > 0 { text.append(NSAttributedString(string: "  ", attributes: [.font: font])) }
            text.append(NSAttributedString(string: seg.text, attributes: [
                .font: font,
                .foregroundColor: NSColor.textColor,
            ]))
        }
        return text
    }

    static func image(mode: IconMode, frame: Int, segments: [Segment], color: IconColor = .system) -> NSImage {
        let text = attributed(segments)
        let textSize = text.length > 0 ? text.size() : .zero
        let width = Self.width(segments: segments)

        let img = NSImage(size: NSSize(width: width, height: height), flipped: false) { _ in
            drawIcon(mode: mode, frame: frame, color: color, in: NSRect(x: 0, y: 0, width: height, height: height))
            if text.length > 0 {
                text.draw(at: NSPoint(x: height + 4, y: (height - textSize.height) / 2))
            }
            return true
        }
        img.isTemplate = false
        return img
    }

    /// Working: the Claude spark animation (falls back to three orbiting dots if its frames can't load).
    /// Resting: the app's "Dock" mark, sessions lined up with a dot. Awaiting permission: one solid
    /// amber dot (whatever the color setting).
    /// Text always stays in the menu bar's own color; only the icon takes the icon color.
    static func drawIcon(mode: IconMode, frame: Int, color: IconColor, in rect: NSRect) {
        let c = NSPoint(x: rect.midX, y: rect.midY)
        let base = color == .orange ? brandOrange : NSColor.textColor
        switch mode {
        case .permission:
            amber.setFill()
            NSBezierPath(ovalIn: NSRect(x: c.x - 4.5, y: c.y - 4.5, width: 9, height: 9)).fill()
        case .resting:
            drawDockMark(in: rect, color: base)
        case .working where SparkIcon.isAvailable:
            SparkIcon.draw(frame: frame, color: base, in: rect)
        case .working:
            let t = CGFloat(frame) / CGFloat(framesPerTurn)
            for i in 0..<3 {
                let phase = CGFloat(i) * 2 * .pi / 3
                let a = .pi / 2 - t * 2 * .pi + phase           // clockwise orbit
                let pulse = 0.5 + 0.5 * sin(t * 4 * .pi + phase) // two breaths per turn
                let r = 4.2 + 1.0 * pulse                         // orbit radius breathes too
                dot(at: NSPoint(x: c.x + r * cos(a), y: c.y + r * sin(a)),
                    radius: 1.5 + 0.8 * pulse, color: base.withAlphaComponent(0.55 + 0.45 * pulse))
            }
        }
    }

    /// The app icon's mark as a one-color 18 pt glyph: three bars of different lengths (sessions)
    /// and a dot beside the top one. Geometry from the design, in an 18×18 box with y down.
    static func drawDockMark(in rect: NSRect, color: NSColor) {
        let s = rect.width / 18
        func bar(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat) {
            let r = NSRect(x: rect.minX + x * s, y: rect.maxY - (y + 2.4) * s, width: w * s, height: 2.4 * s)
            NSBezierPath(roundedRect: r, xRadius: 1.2 * s, yRadius: 1.2 * s).fill()
        }
        color.setFill()
        bar(2.5, 3.5, 8)
        bar(2.5, 7.8, 12.5)
        bar(2.5, 12.1, 6)
        dot(at: NSPoint(x: rect.minX + 14 * s, y: rect.maxY - 4.7 * s), radius: 1.7 * s, color: color)
    }

    private static func dot(at p: NSPoint, radius: CGFloat, color: NSColor) {
        color.setFill()
        NSBezierPath(ovalIn: NSRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2)).fill()
    }
}
