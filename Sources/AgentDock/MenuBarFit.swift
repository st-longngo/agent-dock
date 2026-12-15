import AppKit

/// Keeps the status item from disappearing behind the notch.
///
/// On a notched MacBook, macOS hides a menu bar item outright once it grows too wide to fit
/// right of the notch, and shows it again only when it shrinks. Text like
/// "Running command  13m 5s" was enough to make Agent Dock vanish. So before publishing a label,
/// pick the richest variant (text + timer → timer → icon only) that still fits.
enum MenuBarFit {
    /// macOS hides an item before its left edge reaches the notch area. Measured on a 14" MacBook
    /// Pro: hidden at 19 pt past `auxiliaryTopRightArea.minX`, shown at 42 pt.
    static let notchMargin: CGFloat = 42
    /// Status item width minus its image width, used until the real value can be measured.
    static let defaultPadding: CGFloat = 16

    /// Index of the first candidate whose item width fits within `limit`; the last (smallest)
    /// candidate if none fit; the first if there is no limit (no notch).
    static func pick(candidateWidths: [CGFloat], padding: CGFloat, limit: CGFloat?) -> Int {
        guard let limit, !candidateWidths.isEmpty else { return 0 }
        for (i, w) in candidateWidths.enumerated() where w + padding <= limit { return i }
        return candidateWidths.count - 1
    }

    /// The widest the status item may be: from the notch's right side (plus margin) to the item's
    /// right edge, which stays put because the items to its right don't move. nil = no notch.
    static func limit(statusWindow: NSWindow?) -> CGFloat? {
        guard let window = statusWindow,
              let screen = window.screen ?? NSScreen.main,
              let rightOfNotch = screen.auxiliaryTopRightArea else { return nil }
        return window.frame.maxX - (rightOfNotch.minX + notchMargin)
    }

    /// The NSStatusBarWindow hosting MenuBarExtra's item.
    static func statusWindow() -> NSWindow? {
        NSApp.windows.first { String(describing: type(of: $0)).contains("NSStatusBarWindow") }
    }
}
