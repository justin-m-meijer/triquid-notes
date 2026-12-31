import XCTest
@testable import Trinote

final class NoteClipTests: XCTestCase {
    func testTextBecomesEscapedParagraphs() {
        XCTAssertEqual(NoteClip.text("Hello <b>\n\n  world & co ").html, "<p>Hello &lt;b&gt;</p><p>world &amp; co</p>")
    }

    func testWebLinkAndNoteLink() {
        XCTAssertEqual(NoteClip.url(URL(string: "https://example.com/?a=1&b=2")!).html,
                       "<p><a href=\"https://example.com/?a=1&amp;b=2\">https://example.com/?a=1&amp;b=2</a></p>")
        XCTAssertEqual(NoteClip.url(URL(string: "triquidnotes://note/abc123")!).html,
                       "<p><a class=\"reference-link\" href=\"#root/abc123\">abc123</a></p>")
    }

    func testImageIsAFigureWithDataURI() {
        XCTAssertEqual(NoteClip.image(Data([0xFF]), .jpeg).html, "<figure class=\"image\"><img src=\"data:image/jpeg;base64,/w==\"></figure>")
    }
}
