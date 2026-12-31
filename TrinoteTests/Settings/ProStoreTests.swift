import XCTest
@testable import Trinote

final class ProStoreTests: XCTestCase {
    /// iOS reports the build number someone first downloaded, the Mac the version.
    func testDownloadsBeforeProKeepIt() {
        XCTAssertTrue(ProStore.predatesPro(originalAppVersion: "1"))
        XCTAssertTrue(ProStore.predatesPro(originalAppVersion: "127"))
        XCTAssertFalse(ProStore.predatesPro(originalAppVersion: "\(ProStore.firstProBuild)"))
        XCTAssertFalse(ProStore.predatesPro(originalAppVersion: "131"))

        XCTAssertTrue(ProStore.predatesPro(originalAppVersion: "1.0"))
        XCTAssertTrue(ProStore.predatesPro(originalAppVersion: "1.2"))
        XCTAssertTrue(ProStore.predatesPro(originalAppVersion: "1.2.9"))
        XCTAssertFalse(ProStore.predatesPro(originalAppVersion: ProStore.firstProVersion))
        XCTAssertFalse(ProStore.predatesPro(originalAppVersion: "1.10"))
        XCTAssertFalse(ProStore.predatesPro(originalAppVersion: "2.0"))
    }

    func testUnknownOriginalVersionIsNotGrandfathered() {
        XCTAssertFalse(ProStore.predatesPro(originalAppVersion: ""))
        XCTAssertFalse(ProStore.predatesPro(originalAppVersion: "  "))
    }
}
