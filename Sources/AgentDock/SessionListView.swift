import SwiftUI
import AppKit

/// The dropdown panel: usage, live sessions, options, quit.
struct SessionListView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let err = model.installError {
                Label(err, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: Typography.small)).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }

            SectionHeader("Sessions")
            if model.rows.isEmpty {
                if model.desktopRunning {
                    MenuRow(action: { closePanel(); model.openClaude() }) { Text("Open Claude") }
                } else {
                    Text("No active Claude Code sessions").foregroundStyle(.secondary)
                }
            } else {
                VStack(spacing: 2) {
                    ForEach(model.rows) { s in
                        SessionRow(session: s) {
                            closePanel()
                            model.open(s)
                        }
                    }
                }
            }

            if model.showUsage {
                Divider()
                UsageView(usage: model.usage, probeStatus: model.probeStatus, onRefresh: model.refreshUsage)
            }

            Divider()
            // Every option row has the same height, so the rows sit evenly whatever control they hold.
            VStack(alignment: .leading, spacing: 4) {
                OptionRow(title: "Show text & timer", isOn: $model.showStatus)
                OptionRow(title: "Show usage", isOn: $model.showUsage)
                SegmentedRow(title: "Icon color", selection: $model.iconColor) { $0.title }
                SubmenuRow(title: "Hide idle after", selection: $model.hideIdleAfter) { $0.title }
                    .help("Hide sessions that have been idle this long. The most recent one always stays.")
            }
            Divider()
            VStack(alignment: .leading, spacing: 2) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Version \(HookInstaller.appVersion)")
                }
                .foregroundStyle(.tertiary)
                .padding(.vertical, 4)
                MenuRow(action: model.quit) {
                    HStack {
                        Text("Quit")
                        Spacer()
                        Text("⌘Q").foregroundStyle(.secondary)
                    }
                }
                .keyboardShortcut("q")
            }
        }
        // The system menu font size, so text matches native menu bar menus.
        .font(.system(size: Typography.menu))
        .toggleStyle(.switch)
        .controlSize(.small)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(width: 360)
    }

    private func closePanel() {
        NSApp.keyWindow?.close()
    }
}

/// Height of every row in the options section.
private let optionRowHeight: CGFloat = 24

/// Label pinned left, segmented picker over every case pinned right.
private struct SegmentedRow<Value: CaseIterable & Identifiable & Hashable>: View where Value.AllCases: RandomAccessCollection {
    let title: String
    @Binding var selection: Value
    let label: (Value) -> String

    var body: some View {
        HStack {
            Text(title).lineLimit(1).fixedSize()
            Spacer(minLength: 8)
            Picker(title, selection: $selection) {
                ForEach(Value.allCases) { Text(label($0)).tag($0) }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            // A notch larger than the panel's .small controls so the segments are easy to hit.
            .controlSize(.regular)
            .fixedSize()
        }
        .frame(height: optionRowHeight)
    }
}

/// A menu-item row ("Title   Current ›") that opens a native submenu to its right, with a
/// checkmark on the current choice, like a submenu in a menu bar menu. The panel is a SwiftUI
/// window, not an NSMenu, so the submenu is an NSMenu popped up beside the row: on hover after
/// a short delay, as native submenus open, or on click.
private struct SubmenuRow<Value: CaseIterable & Hashable>: View where Value.AllCases: RandomAccessCollection {
    let title: String
    @Binding var selection: Value
    let label: (Value) -> String
    @State private var hovering = false
    @State private var isOpen = false
    @State private var anchor = MenuAnchor()
    @State private var pendingOpen: DispatchWorkItem?
    @State private var closedAt = Date.distantPast

    private var highlighted: Bool { hovering || isOpen }

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
            Spacer()
            Text(label(selection)).foregroundStyle(highlighted ? Color.white.opacity(0.85) : Color.secondary)
            Image(systemName: "chevron.right").font(.system(size: Typography.small, weight: .semibold))
        }
        .padding(.horizontal, 8)
        .frame(height: optionRowHeight)
        .foregroundStyle(highlighted ? Color.white : Color.primary)
        .background(RoundedRectangle(cornerRadius: 5).fill(highlighted ? Color.accentColor : .clear))
        .background(MenuAnchorView(anchor: anchor))
        .contentShape(Rectangle())
        .onTapGesture { openMenu() }
        .padding(.horizontal, -8)
        .onHover { h in
            withAnimation(.easeOut(duration: 0.12)) { hovering = h }
            pendingOpen?.cancel()
            // A hover event right after the menu closes is the pointer settling, not a new visit.
            guard h, Date().timeIntervalSince(closedAt) > 0.3 else { return }
            let work = DispatchWorkItem { if hovering, !isOpen { openMenu() } }
            pendingOpen = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: work)
        }
    }

    private func openMenu() {
        pendingOpen?.cancel()
        guard !isOpen, let view = anchor.view, let window = view.window else { return }
        let menu = NSMenu()
        menu.autoenablesItems = false
        for value in Value.allCases {
            let target = MenuAction { selection = value }
            let item = NSMenuItem(title: label(value), action: #selector(MenuAction.fire), keyEquivalent: "")
            item.target = target
            item.representedObject = target  // the item holds the only strong reference
            item.state = value == selection ? .on : .off
            menu.addItem(item)
        }
        isOpen = true
        let screen = (window.screen ?? NSScreen.main)?.visibleFrame ?? .infinite
        let rowRect = window.convertToScreen(view.convert(view.bounds, to: nil))
        // Like a native submenu: just past the panel's right edge, first item level with the row;
        // flipped to the left of the panel when the screen has no room on the right.
        let gap: CGFloat = 6, lift: CGFloat = 5
        let size = menu.size
        var local = NSPoint(x: view.bounds.maxX + gap, y: view.bounds.maxY + lift)
        if rowRect.maxX + gap + size.width > screen.maxX { local.x = view.bounds.minX - gap - size.width }
        let topLeft = window.convertPoint(toScreen: view.convert(local, to: nil))
        var menuRect = NSRect(x: topLeft.x, y: topLeft.y - size.height, width: size.width, height: size.height)
        if menuRect.minY < screen.minY { menuRect.origin.y = screen.minY }  // AppKit nudges it up too
        // The strip between row and menu, so moving across to the menu doesn't count as leaving.
        let bridge = NSRect(x: min(rowRect.maxX, menuRect.maxX), y: menuRect.minY,
                            width: abs(menuRect.midX > rowRect.midX ? menuRect.minX - rowRect.maxX : rowRect.minX - menuRect.maxX),
                            height: max(menuRect.height, rowRect.maxY - menuRect.minY))
        let closer = LeaveCloser(menu: menu, keepOpen: [rowRect, bridge, menuRect])
        // Blocks until the menu closes; the closer's timer runs in the menu's event-tracking mode.
        menu.popUp(positioning: nil, at: local, in: view)
        closer.stop()
        isOpen = false
        hovering = false
        closedAt = Date()
    }
}

/// An NSMenu popped up from a view stays open until a click or Esc. Native submenus close when
/// the pointer moves elsewhere; this does the same: it cancels the menu, without its fade-out, as
/// soon as the pointer is outside the row, the menu and the strip between them.
private final class LeaveCloser {
    private var timer: Timer?

    init(menu: NSMenu, keepOpen: [NSRect]) {
        let areas = keepOpen.map { $0.insetBy(dx: -1, dy: -1) }
        // Polled at about display rate, so the menu goes the moment the pointer is out.
        let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak menu] _ in
            guard let menu, !areas.contains(where: { $0.contains(NSEvent.mouseLocation) }) else { return }
            menu.cancelTrackingWithoutAnimation()  // no fade-out
        }
        RunLoop.main.add(t, forMode: .common)  // .common includes the menu's event-tracking mode
        timer = t
    }

    func stop() { timer?.invalidate(); timer = nil }
}

/// Hands SubmenuRow the AppKit view behind the row, to position its menu against.
private final class MenuAnchor { weak var view: NSView? }

private struct MenuAnchorView: NSViewRepresentable {
    let anchor: MenuAnchor
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        anchor.view = v
        return v
    }
    func updateNSView(_ nsView: NSView, context: Context) { anchor.view = nsView }
}

private final class MenuAction: NSObject {
    let run: () -> Void
    init(_ run: @escaping () -> Void) { self.run = run }
    @objc func fire() { run() }
}

private struct SectionHeader: View {
    let title: String
    init(_ title: String) { self.title = title }
    var body: some View { Text(title).font(.system(size: Typography.secondary)).foregroundStyle(.secondary) }
}

/// A clickable row that highlights like a native menu item: accent background,
/// white text, a quick fade in/out. The highlight bleeds 8 pt past the text on each side.
private struct MenuRow<Label: View>: View {
    let action: () -> Void
    @ViewBuilder let label: () -> Label
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            label()
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .foregroundStyle(hovering ? Color.white : Color.primary)
                .background(RoundedRectangle(cornerRadius: 5).fill(hovering ? Color.accentColor : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, -8)
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
    }
}

/// Label pinned left, switch pinned right; clicking the label flips the switch too.
private struct OptionRow: View {
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Toggle(title, isOn: $isOn).labelsHidden()
        }
        .frame(height: optionRowHeight)
        .contentShape(Rectangle())
        .onTapGesture { isOn.toggle() }
    }
}

private struct SessionRow: View {
    let session: Session
    let action: () -> Void

    var body: some View {
        MenuRow(action: action) { content }
            .help([session.name, session.branch, session.cwd].filter { !$0.isEmpty }.joined(separator: "\n"))
    }

    private var content: some View {
        HStack(spacing: 8) {
            statusIcon.frame(width: 16, height: 16)
            VStack(alignment: .leading, spacing: 1) {
                Text(session.name).lineLimit(1).truncationMode(.tail)
                if !subtitle.isEmpty {
                    Text(subtitle).font(.system(size: Typography.small)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
            }
            Spacer(minLength: 4)
            if session.eff.isWorking, session.startedAt > 0 {
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    Text(AppModel.elapsed(Int(max(0, ctx.date.timeIntervalSince1970 - session.startedAt))))
                        .font(.system(size: Typography.secondary).monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            if !session.surfaceTag.isEmpty {
                Text(session.surfaceTag)
                    .font(.system(size: Typography.pill, weight: .semibold))
                    .padding(.horizontal, 4).padding(.vertical, 1)
                    .background(RoundedRectangle(cornerRadius: 3).stroke(.secondary.opacity(0.6)))
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// Branch, plus what the session is doing when it isn't resting.
    private var subtitle: String {
        var parts: [String] = []
        if !session.branch.isEmpty { parts.append(session.branch) }
        switch session.eff {
        case .permission: parts.append("Awaiting permission")
        case .thinking, .tool: if !session.label.isEmpty { parts.append(session.label) }
        case .idle: break
        }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder private var statusIcon: some View {
        switch session.eff {
        case .thinking, .tool:
            ProgressView().controlSize(.small).scaleEffect(0.7)
        case .permission:
            Circle().fill(Color(nsColor: LabelRenderer.amber)).frame(width: 8, height: 8)
        case .idle:
            Image(systemName: "chevron.right").font(.system(size: Typography.pill + 1, weight: .semibold)).foregroundStyle(.secondary)
        }
    }
}
