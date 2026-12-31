import XCTest
@testable import Trinote

final class WelcomeSectionOrderTests: XCTestCase {
    func testEmptyStoredOrderIsTheDefault() {
        XCTAssertEqual(WelcomeSection.ordered(""), WelcomeSection.allCases)
    }

    func testStoredOrderComesFirstAndMissingSectionsAreAppended() {
        XCTAssertEqual(WelcomeSection.ordered("favorites,todos"), [.favorites, .todos, .tips, .capture, .recents])
    }

    func testUnknownAndRepeatedNamesAreIgnoredAndOrderRoundTrips() {
        let order = WelcomeSection.ordered("recents,bogus,tips,recents")
        XCTAssertEqual(order, [.recents, .tips, .capture, .todos, .favorites])
        XCTAssertEqual(WelcomeSection.ordered(WelcomeSection.storage(order)), order)
    }
}
