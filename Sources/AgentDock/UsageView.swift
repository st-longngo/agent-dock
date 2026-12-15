import SwiftUI

/// "Your usage limits", laid out like Claude's own usage card:
///   5-hour limit            Resets at 7:10 PM   5%
///   ▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬▬
///   Weekly · all models     Resets Wed 4:00 AM  67%
struct UsageView: View {
    let usage: Usage?
    let probeStatus: UsageProbe.Status
    let onRefresh: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Your usage limits").font(.system(size: Typography.secondary)).foregroundStyle(.secondary)
                Spacer()
                if probeStatus == .running {
                    ProgressView().controlSize(.small).scaleEffect(0.6).frame(width: 16, height: 16)
                } else {
                    Button(action: onRefresh) { Image(systemName: "arrow.clockwise") }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.secondary)
                        .frame(width: 16, height: 16)
                }
            }
            .help(updatedText)

            if let u = usage {
                if let w = u.fiveHour { LimitRow(title: "5-hour limit", window: w) }
                if let w = u.sevenDay { LimitRow(title: "Weekly · all models", window: w) }
                if let err = errorText {
                    Text(err).font(.system(size: Typography.caption)).foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text(emptyText)
                    .font(.system(size: Typography.small)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Shown as the header's tooltip: how fresh the numbers are and where they came from.
    private var updatedText: String {
        guard let u = usage else { return "Refresh usage (runs claude /usage)" }
        let source = u.source == "cli" ? "claude /usage" : "status line"
        return "Updated \(Self.relative(u.updatedAt, now: Date())) via \(source). Click ↻ to refresh."
    }

    private var errorText: String? {
        switch probeStatus {
        case .failed(let msg): return msg
        case .cliNotFound: return "Claude Code CLI not found."
        default: return nil
        }
    }

    private var emptyText: String {
        switch probeStatus {
        case .running:
            return "Loading usage…"
        case .cliNotFound:
            return "Claude Code CLI not found. Install it to load usage, or run claude in a terminal so its status line reports usage."
        case .failed(let msg):
            return msg
        case .idle:
            return "No usage limits reported (Pro, Max and Team plans)."
        }
    }

    static func relative(_ ts: Double, now: Date) -> String {
        guard ts > 0 else { return "—" }
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .full
        return f.localizedString(for: Date(timeIntervalSince1970: ts), relativeTo: now)
    }
}

private struct LimitRow: View {
    let title: String
    let window: UsageWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title).font(.system(size: Typography.menu)).lineLimit(1)
                Spacer(minLength: 8)
                if window.resetsAt > 0 {
                    Text(Self.resetText(window.resetsAt)).font(.system(size: Typography.secondary)).foregroundStyle(.secondary).lineLimit(1)
                }
                Text("\(Int(window.usedPercentage.rounded()))%")
                    .font(.system(size: Typography.secondary).monospacedDigit())
                    .foregroundStyle(window.level == .normal ? AnyShapeStyle(.secondary) : AnyShapeStyle(color))
            }
            UsageBar(fraction: window.usedPercentage / 100, color: color)
        }
    }

    private var color: Color {
        switch window.level {
        case .normal: return .accentColor
        case .warning: return .orange
        case .critical: return .red
        }
    }

    /// "Resets at 7:10 PM" later today, otherwise "Resets Wed 4:00 AM", as Claude shows it.
    static func resetText(_ ts: Double, now: Date = Date()) -> String {
        let date = Date(timeIntervalSince1970: ts)
        let f = DateFormatter()
        f.locale = .current
        if Calendar.current.isDate(date, inSameDayAs: now) {
            f.setLocalizedDateFormatFromTemplate("jmm")
            return "Resets at \(f.string(from: date))"
        }
        f.setLocalizedDateFormatFromTemplate("EEE jmm")
        return "Resets \(f.string(from: date))"
    }
}

/// Thin rounded bar like Claude's, instead of the taller system ProgressView.
private struct UsageBar: View {
    let fraction: Double
    let color: Color

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.1))
                Capsule().fill(color)
                    .frame(width: max(fraction > 0 ? 4 : 0, geo.size.width * min(max(fraction, 0), 1)))
            }
        }
        .frame(height: 5)
    }
}
