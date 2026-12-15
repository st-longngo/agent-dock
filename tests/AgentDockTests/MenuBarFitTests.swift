import XCTest
@testable import AgentDock

final class MenuBarFitTests: XCTestCase {
    // Widths for [text + timer, timer, icon only].
    let widths: [CGFloat] = [180, 70, 18]

    func testNoNotchKeepsEverything() {
        XCTAssertEqual(MenuBarFit.pick(candidateWidths: widths, padding: 16, limit: nil), 0)
    }

    func testDropsTextThenTimer() {
        XCTAssertEqual(MenuBarFit.pick(candidateWidths: widths, padding: 16, limit: 200), 0)
        // The case that made the item vanish: text + timer no longer fits, the timer alone does.
        XCTAssertEqual(MenuBarFit.pick(candidateWidths: widths, padding: 16, limit: 150), 1)
        XCTAssertEqual(MenuBarFit.pick(candidateWidths: widths, padding: 16, limit: 40), 2)
    }

    func testFallsBackToSmallestWhenNothingFits() {
        XCTAssertEqual(MenuBarFit.pick(candidateWidths: widths, padding: 16, limit: 10), 2)
    }
}
