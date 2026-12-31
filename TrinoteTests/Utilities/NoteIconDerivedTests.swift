import XCTest
@testable import Trinote

/// Trilium 0.107+ `getNoteIcon` defaults for text notes without an icon of their own.
final class NoteIconDerivedTests: XCTestCase {
    private func icon(_ labels: [String: String], isText: Bool = true) -> String? {
        NoteIconClassResolver.geoDefaultIconClass(isTextNote: isText) { labels[$0] }
    }

    func testClippingsTakeTheirIconFromClipType() {
        XCTAssertEqual(icon(["clipType": "page"]), "bx bx-globe")
        XCTAssertEqual(icon(["clipType": "note"]), "bx bx-bookmark")
        XCTAssertEqual(icon(["clipType": "clippings"]), "bx bx-paperclip")
        XCTAssertEqual(icon(["clipType": "tabs"]), "bx bx-window-alt")
        XCTAssertEqual(icon(["clipType": "share"]), "bx bx-share")
        XCTAssertNil(icon(["clipType": "unknown"]))
    }

    func testAPlaceOutranksAClipping() {
        XCTAssertEqual(icon(["geolocation": "52.1,5.1", "clipType": "page"]), "bx bx-pin")
        XCTAssertEqual(icon(["mapPosition": "10,20"]), "bx bx-pin")
        XCTAssertEqual(icon(["mapShape": "circle:1"]), "bx bx-shape-circle")
    }

    func testMeetingsAndEvents() {
        XCTAssertEqual(icon(["meetingRecording": ""]), "bx bx-conversation")
        XCTAssertEqual(icon(["startDate": "2026-12-01"]), "bx bx-calendar-event")
        XCTAssertEqual(icon(["calendar:startDate": "begin", "begin": "2026-12-01"]), "bx bx-calendar-event")
        XCTAssertNil(icon(["startDate": ""]))
    }

    func testOnlyTextNotes() {
        XCTAssertNil(icon(["clipType": "page"], isText: false))
    }
}
