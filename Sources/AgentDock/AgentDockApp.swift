import SwiftUI
import AppKit

@main
struct AgentDockApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    // Not observed here: observing at the App level would rebuild the whole scene on every change.
    private let model = AppModel.shared

    var body: some Scene {
        MenuBarExtra {
            SessionListView(model: model)
        } label: {
            MenuBarLabel(label: LabelModel.shared)
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // No Dock icon even when run unbundled (the .app also sets LSUIElement).
        NSApp.setActivationPolicy(.accessory)
        // Everything the app writes under ~/.claude/agent-dock (usage, app path, quit marker,
        // probe folder) is private to the user: 0600 files, 0700 folders. Child processes
        // (node install.js, claude -p /usage) inherit this too.
        umask(0o077)
        AppModel.shared.start()
        if let path = ProcessInfo.processInfo.environment["AGENT_DOCK_SNAPSHOT"] {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { Self.snapshotPanel(to: path) }
        }
    }

    /// Debug aid: every icon mode × color, on a light and a dark menu bar background.
    static func snapshotLabels(to path: String) {
        let modes: [LabelRenderer.IconMode] = [.resting, .working, .permission]
        let cellW: CGFloat = 90, cellH: CGFloat = 26, scale: CGFloat = 2
        let size = NSSize(width: cellW * CGFloat(modes.count * IconColor.allCases.count), height: cellH * 2)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        for (row, name) in [NSAppearance.Name.aqua, .darkAqua].enumerated() {
            let y = CGFloat(1 - row) * cellH
            (row == 0 ? NSColor(white: 0.93, alpha: 1) : NSColor(white: 0.18, alpha: 1)).setFill()
            NSRect(x: 0, y: y, width: size.width, height: cellH).fill()
            NSAppearance(named: name)!.performAsCurrentDrawingAppearance {
                var x: CGFloat = 6
                for color in IconColor.allCases {
                    for mode in modes {
                        let img = LabelRenderer.image(mode: mode, frame: 5, segments: mode == .resting ? [] : [.init(text: "1m 2s")], color: color)
                        img.draw(at: NSPoint(x: x, y: y + (cellH - img.size.height) / 2), from: .zero, operation: .sourceOver, fraction: 1)
                        x += cellW
                    }
                }
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }

    /// Debug aid (README picture): the menu bar with Agent Dock's item working, and the open
    /// dropdown under it, on a plain desktop background.
    static func snapshotHero(panel: NSBitmapImageRep, size panelSize: NSSize, to path: String) {
        let w: CGFloat = panelSize.width + 150, barH: CGFloat = 30, gap: CGFloat = 8, bottom: CGFloat = 36
        let h = barH + gap + panelSize.height + bottom
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(w * 2), pixelsHigh: Int(h * 2),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        rep.size = NSSize(width: w, height: h)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSAppearance(named: .aqua)!.performAsCurrentDrawingAppearance {
            NSGradient(starting: NSColor(srgbRed: 0.91, green: 0.89, blue: 0.86, alpha: 1),
                       ending: NSColor(srgbRed: 0.83, green: 0.80, blue: 0.76, alpha: 1))?
                .draw(in: NSRect(x: 0, y: 0, width: w, height: h), angle: -90)

            // Menu bar: Agent Dock's item, then the clock at the right edge.
            NSColor(white: 0.98, alpha: 0.88).setFill()
            NSRect(x: 0, y: h - barH, width: w, height: barH).fill()
            let clock = NSAttributedString(string: "Tue 15:40", attributes: [
                .font: NSFont.menuBarFont(ofSize: 0), .foregroundColor: NSColor.textColor])
            let clockX = w - 16 - clock.size().width
            clock.draw(at: NSPoint(x: clockX, y: h - barH + (barH - clock.size().height) / 2))
            let label = LabelRenderer.image(mode: .working, frame: 3,
                                            segments: [.init(text: "Running command"), .init(text: "2m 10s")],
                                            color: .orange)
            let itemRect = NSRect(x: clockX - 22 - label.size.width - 8, y: h - barH + 3,
                                  width: label.size.width + 16, height: barH - 6)
            NSColor(white: 0, alpha: 0.08).setFill()   // the item's pressed highlight while its menu is open
            NSBezierPath(roundedRect: itemRect, xRadius: 5, yRadius: 5).fill()
            label.draw(at: NSPoint(x: itemRect.minX + 8, y: h - barH + (barH - label.size.height) / 2),
                       from: .zero, operation: .sourceOver, fraction: 1)

            // The dropdown, right-aligned under the item, with a soft shadow and hairline edge.
            let px = min(w - 16 - panelSize.width, itemRect.maxX - panelSize.width + 40)
            let panelRect = NSRect(x: px, y: bottom, width: panelSize.width, height: panelSize.height)
            let outline = NSBezierPath(roundedRect: panelRect, xRadius: 12, yRadius: 12)
            NSGraphicsContext.saveGraphicsState()
            let shadow = NSShadow()
            shadow.shadowColor = NSColor(white: 0, alpha: 0.22)
            shadow.shadowBlurRadius = 18
            shadow.shadowOffset = NSSize(width: 0, height: -6)
            shadow.set()
            NSColor.windowBackgroundColor.setFill()
            outline.fill()
            NSGraphicsContext.restoreGraphicsState()
            NSGraphicsContext.saveGraphicsState()
            outline.addClip()
            panel.draw(in: panelRect)
            NSGraphicsContext.restoreGraphicsState()
            NSColor(white: 0, alpha: 0.12).setStroke()
            outline.lineWidth = 1
            outline.stroke()
        }
        NSGraphicsContext.restoreGraphicsState()
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }

    /// Debug aid: renders the dropdown panel to a PNG and quits (the menu can't be opened by scripts).
    static func snapshotPanel(to path: String) {
        let host = NSHostingView(rootView: SessionListView(model: AppModel.shared))
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.appearance = NSAppearance(named: .aqua)
        window.backgroundColor = .windowBackgroundColor
        host.layoutSubtreeIfNeeded()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
                snapshotHero(panel: rep, size: host.bounds.size,
                             to: (path as NSString).deletingPathExtension + "-hero.png")
            }
            snapshotLabels(to: (path as NSString).deletingPathExtension + "-labels.png")
            exit(0)
        }
    }
}

private struct MenuBarLabel: View {
    @ObservedObject var label: LabelModel
    var body: some View { Image(nsImage: label.image) }
}
