import XCTest
@testable import Trinote

@MainActor
final class ReviewPromptTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "ReviewPromptTests"

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    private func day(_ n: Int) -> Date {
        Date(timeIntervalSince1970: 1_790_000_000 + Double(n) * 86_400)
    }

    func testNoPromptBeforeEnoughDaysOfUse() {
        for n in 0..<3 { ReviewPrompt.recordSave(now: day(n), defaults: defaults) }
        XCTAssertFalse(ReviewPrompt.shouldAsk(now: day(10), defaults: defaults, version: "1.2"))
    }

    func testSeveralSavesOnOneDayCountOnce() {
        for _ in 0..<20 { ReviewPrompt.recordSave(now: day(0), defaults: defaults) }
        XCTAssertFalse(ReviewPrompt.shouldAsk(now: day(10), defaults: defaults, version: "1.2"))
    }

    func testNoPromptInTheFirstWeek() {
        for n in 0..<5 { ReviewPrompt.recordSave(now: day(n), defaults: defaults) }
        XCTAssertFalse(ReviewPrompt.shouldAsk(now: day(6), defaults: defaults, version: "1.2"))
        XCTAssertTrue(ReviewPrompt.shouldAsk(now: day(7), defaults: defaults, version: "1.2"))
    }

    func testAsksOncePerVersion() {
        for n in 0..<5 { ReviewPrompt.recordSave(now: day(n), defaults: defaults) }
        defaults.set("1.2", forKey: "reviewPrompt.promptedVersion")
        XCTAssertFalse(ReviewPrompt.shouldAsk(now: day(30), defaults: defaults, version: "1.2"))
        XCTAssertTrue(ReviewPrompt.shouldAsk(now: day(30), defaults: defaults, version: "1.3"))
    }
}
