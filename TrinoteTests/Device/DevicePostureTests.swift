import XCTest
@testable import Trinote

final class DevicePostureTests: XCTestCase {

    /// iPhone Duo inner display, portrait (669×951 pt): the fold halves the height.
    private let innerPortrait = CGSize(width: 669, height: 951)
    /// Inner display held landscape, like a book.
    private let innerLandscape = CGSize(width: 951, height: 669)

    func testNoHingeIsFlat() {
        let geometry = HingeGeometry(status: .unknown, frameInWindow: nil, windowSize: innerPortrait)
        XCTAssertEqual(geometry.posture, .flat)
        XCTAssertEqual(geometry.lowerSegmentHeight, 0)
        XCTAssertNil(geometry.leadingSegmentWidth)
    }

    func testBarsAtSideFollowsTheSystemEdge() {
        XCTAssertFalse(HingeGeometry().barsAtSide)
        XCTAssertTrue(HingeGeometry(verticalBarEdge: .trailing).barsAtSide)
        XCTAssertTrue(HingeGeometry(verticalBarEdge: .leading).barsAtSide)
    }

    func testSideStripOffsetMovesTowardsATrailingStripOnly() {
        let trailing = HingeGeometry(windowSafeAreaSide: 80, verticalBarEdge: .trailing)
        XCTAssertEqual(trailing.sideStripOffset(trailingPadding: 16, width: 52), 40 + 16 + 26)

        // The strip on the other side, or none: the button stays on the window.
        let leading = HingeGeometry(windowSafeAreaSide: 80, verticalBarEdge: .leading)
        XCTAssertEqual(leading.sideStripOffset(trailingPadding: 16, width: 52), 0)
        XCTAssertEqual(HingeGeometry(windowSafeAreaSide: 80).sideStripOffset(trailingPadding: 16, width: 52), 0)
    }

    func testFullyOpenIsFlatEvenWithAHinge() {
        let hinge = HingeGeometry.fallbackHingeFrame(windowSize: innerPortrait, screenSize: innerPortrait)
        let geometry = HingeGeometry(status: .fullyOpen, frameInWindow: hinge, windowSize: innerPortrait)
        XCTAssertEqual(geometry.posture, .flat)
    }

    func testPartiallyOpenWithHorizontalHingeIsTabletop() {
        let hinge = HingeGeometry.fallbackHingeFrame(windowSize: innerPortrait, screenSize: innerPortrait)
        let geometry = HingeGeometry(status: .partiallyOpen, frameInWindow: hinge, windowSize: innerPortrait, windowSafeAreaBottom: 20)
        XCTAssertEqual(geometry.posture, .tabletop)
        // Below the 24 pt band centred on 475.5, above the 20 pt home indicator area.
        XCTAssertEqual(geometry.lowerSegmentHeight, 951 - 20 - (951 / 2 + 12), accuracy: 0.01)
    }

    func testPartiallyOpenWithVerticalHingeIsBook() {
        let hinge = HingeGeometry.fallbackHingeFrame(windowSize: innerLandscape, screenSize: innerLandscape)
        let geometry = HingeGeometry(status: .partiallyOpen, frameInWindow: hinge, windowSize: innerLandscape)
        XCTAssertEqual(geometry.posture, .book)
        XCTAssertEqual(geometry.leadingSegmentWidth ?? 0, 951 / 2, accuracy: 0.01)
        XCTAssertEqual(geometry.lowerSegmentHeight, 0)
    }

    /// Split View or Slide Over: the window is not the whole display, so no hinge is assumed.
    func testFallbackNeedsAFullScreenWindow() {
        XCTAssertNil(HingeGeometry.fallbackHingeFrame(windowSize: CGSize(width: 400, height: 951), screenSize: innerPortrait))
    }

    /// A reserved region reported by the system wins over the fallback's guess.
    func testReportedRegionDeterminesOrientation() {
        let reported = CGRect(x: 0, y: 440, width: 669, height: 30)
        let geometry = HingeGeometry(status: .partiallyOpen, frameInWindow: reported, windowSize: innerPortrait)
        XCTAssertTrue(geometry.isHorizontal)
        XCTAssertEqual(geometry.lowerSegmentHeight, 951 - 470, accuracy: 0.01)
    }

    func testNoteLinkParsing() throws {
        let link = try XCTUnwrap(NoteLink(url: URL(string: "triquidnotes://note/abc123XYZ?edit=1")!))
        XCTAssertEqual(link.noteId, "abc123XYZ")
        XCTAssertTrue(link.startInEditMode)
        XCTAssertNil(NoteLink(url: URL(string: "triquidnotes://note/")!))
        XCTAssertNil(NoteLink(url: URL(string: "triquidnotes://note/..%2Fx")!))
        XCTAssertNil(NoteLink(url: URL(string: "https://note/abc")!))
        XCTAssertEqual(NoteLink.url(for: "abc")?.absoluteString, "triquidnotes://note/abc")
    }
}
