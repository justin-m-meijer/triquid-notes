import XCTest
@testable import Trinote

final class EditorReloadRecoveryTests: XCTestCase {
    func testReloadsStopAfterTheBudgetAndComeBackAfterTheWindow() {
        var recovery = EditorReloadRecovery()
        let start = Date()
        for _ in 0..<EditorReloadRecovery.maxReloads {
            XCTAssertTrue(recovery.allowsReload(at: start))
        }
        XCTAssertFalse(recovery.allowsReload(at: start.addingTimeInterval(1)))
        XCTAssertTrue(recovery.allowsReload(at: start.addingTimeInterval(EditorReloadRecovery.window)))
    }

    func testTheReloadedPageShowsTheNewestContent() {
        XCTAssertEqual(EditorReloadRecovery.content(pending: "queued", latest: "edits", initial: "opened"), "queued")
        XCTAssertEqual(EditorReloadRecovery.content(pending: nil, latest: "edits", initial: "opened"), "edits")
        XCTAssertEqual(EditorReloadRecovery.content(pending: nil, latest: nil, initial: "opened"), "opened")
    }

    func testRestoredEditsDoNotBecomeTheAutosaveBaseline() {
        XCTAssertFalse(EditorReloadRecovery.reportsLoadedContentAfterReload(alreadyReported: false, receivedChanges: true))
        XCTAssertFalse(EditorReloadRecovery.reportsLoadedContentAfterReload(alreadyReported: true, receivedChanges: false))
        XCTAssertTrue(EditorReloadRecovery.reportsLoadedContentAfterReload(alreadyReported: false, receivedChanges: false))
    }
}
