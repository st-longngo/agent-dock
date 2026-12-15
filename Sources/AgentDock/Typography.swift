import AppKit

/// Font sizes taken from the system instead of hard-coded points, so Agent Dock's text
/// matches native menus and the menu bar and follows the system if those sizes change.
/// Smaller roles step down from the system menu size, keeping their relative hierarchy.
enum Typography {
    /// Native menu item text (NSFont.menuFont default): rows, toggles, Quit, limit names.
    static var menu: CGFloat { NSFont.menuFont(ofSize: 0).pointSize }
    /// Section headers, reset times, percentages, shortcuts.
    static var secondary: CGFloat { menu - 1 }
    /// Session subtitles and explanatory text.
    static var small: CGFloat { menu - 2 }
    /// Error lines.
    static var caption: CGFloat { menu - 3 }
    /// The CLI / APP pill.
    static var pill: CGFloat { max(8, menu - 4) }

    /// Menu bar text (NSFont.menuBarFont default), with monospaced digits so the timer doesn't jitter.
    static var menuBarFont: NSFont {
        NSFont.monospacedDigitSystemFont(ofSize: NSFont.menuBarFont(ofSize: 0).pointSize, weight: .regular)
    }
}
