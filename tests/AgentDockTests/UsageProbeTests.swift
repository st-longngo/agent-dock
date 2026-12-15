import XCTest
@testable import AgentDock

final class UsageProbeTests: XCTestCase {
    private let saigon = TimeZone(identifier: "Asia/Saigon")!

    private func date(_ y: Int, _ mo: Int, _ d: Int, _ h: Int, _ mi: Int = 0, tz: TimeZone) -> Date {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        return cal.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi))!
    }

    /// Real `claude -p /usage` output captured from Claude Code 2.1.347.
    func testParsesRealOutput() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "usage-output", withExtension: "txt"))
        let text = try String(contentsOf: url, encoding: .utf8)
        let now = date(2026, 12, 15, 14, 50, tz: saigon)

        let u = try XCTUnwrap(UsageProbe.parse(text, now: now))
        XCTAssertEqual(u.source, "cli")
        XCTAssertEqual(u.fiveHour?.usedPercentage, 3)
        XCTAssertEqual(u.fiveHour?.resetsAt, date(2026, 12, 15, 19, 10, tz: saigon).timeIntervalSince1970)
        // "Current week (all models)", not the model-scoped "Current week (Fable)" line.
        XCTAssertEqual(u.sevenDay?.usedPercentage, 66)
        XCTAssertEqual(u.sevenDay?.resetsAt, date(2026, 12, 16, 4, tz: saigon).timeIntervalSince1970)
    }

    func testResetAcrossNewYearAndTimeOnly() {
        let now = date(2026, 12, 30, 22, tz: saigon)
        let jan = UsageProbe.resetDate(month: "Jan", day: 2, hour: 9, minute: 0, ampm: "am", zone: "Asia/Saigon", now: now)
        XCTAssertEqual(jan, date(2027, 1, 2, 9, tz: saigon))

        // Time only and already past today → tomorrow.
        let t = UsageProbe.resetDate(month: nil, day: nil, hour: 3, minute: 30, ampm: "am", zone: "Asia/Saigon", now: now)
        XCTAssertEqual(t, date(2026, 12, 31, 3, 30, tz: saigon))

        // 12am / 12pm edge cases.
        XCTAssertEqual(UsageProbe.resetDate(month: "Dec", day: 31, hour: 12, minute: 0, ampm: "am", zone: "Asia/Saigon", now: now),
                       date(2026, 12, 31, 0, tz: saigon))
        XCTAssertEqual(UsageProbe.resetDate(month: "Dec", day: 31, hour: 12, minute: 0, ampm: "pm", zone: "Asia/Saigon", now: now),
                       date(2026, 12, 31, 12, tz: saigon))
    }

    func testUnrecognizedOutputIsNil() {
        XCTAssertNil(UsageProbe.parse("Not logged in. Run /login.", now: Date()))
        // A session line without a reset is still usable.
        let u = UsageProbe.parse("Current session: 0% used", now: Date())
        XCTAssertEqual(u?.fiveHour?.usedPercentage, 0)
        XCTAssertEqual(u?.fiveHour?.resetsAt, 0)
    }
}
