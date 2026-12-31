import XCTest
@testable import Trinote

final class TriliumHashLinkNavigationTests: XCTestCase {

    func testParsesAttachmentReferenceLinkFromHref() throws {
        let parsed = try XCTUnwrap(
            TriliumHashLinkNavigation.parse(href: "#root/noteABC?viewMode=attachments&attachmentId=attXYZ")
        )
        XCTAssertEqual(parsed.noteId, "noteABC")
        XCTAssertEqual(parsed.viewMode, "attachments")
        XCTAssertEqual(parsed.attachmentId, "attXYZ")
    }

    func testParsesAttachmentReferenceLinkFromURL() throws {
        let url = try XCTUnwrap(URL(string: "#root/noteABC?viewMode=attachments&attachmentId=attXYZ"))
        let parsed = try XCTUnwrap(TriliumHashLinkNavigation.parse(url: url))
        XCTAssertEqual(parsed.noteId, "noteABC")
        XCTAssertEqual(parsed.viewMode, "attachments")
        XCTAssertEqual(parsed.attachmentId, "attXYZ")
    }

    func testParsesPlainInternalNoteLink() throws {
        let parsed = try XCTUnwrap(TriliumHashLinkNavigation.parse(href: "#root/parent/noteChild"))
        XCTAssertEqual(parsed.noteId, "noteChild")
        XCTAssertNil(parsed.viewMode)
        XCTAssertNil(parsed.attachmentId)
    }

    // MARK: - Trilium 0.108 links to a block or a bookmark

    func testBlockLinkKeepsNoteAndBlock() {
        let parsed = TriliumHashLinkNavigation.parse(href: "#root/abc/def123?block=h1XyZ")
        XCTAssertEqual(parsed?.noteId, "def123")
        XCTAssertEqual(parsed?.scrollTarget, .block("h1XyZ"))
    }

    func testBlockRangeScrollsToItsFirstBlock() {
        let parsed = TriliumHashLinkNavigation.parse(href: "#root/n1?block=start1:end2")
        XCTAssertEqual(parsed?.scrollTarget, .block("start1"))
    }

    func testEncodedBlockIdIsDecoded() {
        let parsed = TriliumHashLinkNavigation.parse(href: "#root/n1?block=a%20b")
        XCTAssertEqual(parsed?.scrollTarget, .block("a b"))
    }

    func testBookmarkLink() {
        let parsed = TriliumHashLinkNavigation.parse(href: "#root/n1?bookmark=Rights")
        XCTAssertEqual(parsed?.noteId, "n1")
        XCTAssertEqual(parsed?.scrollTarget, .bookmark("Rights"))
    }

    func testPlainNoteLinkHasNoScrollTarget() {
        XCTAssertNil(TriliumHashLinkNavigation.parse(href: "#root/n1")?.scrollTarget)
    }

    @MainActor
    func testPendingScrollAppliesOnce() {
        PendingNoteLinkScroll.set(.block("b1"), for: "noteX")
        XCTAssertEqual(PendingNoteLinkScroll.take(for: "noteX"), .block("b1"))
        XCTAssertNil(PendingNoteLinkScroll.take(for: "noteX"))
    }
}
