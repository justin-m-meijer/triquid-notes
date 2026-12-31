import XCTest
@testable import Trinote

final class QuickCaptureNoteBuilderTests: XCTestCase {

    func testLinesBecomeEscapedParagraphs() {
        let html = QuickCaptureNoteBuilder.html(body: "Buy milk\n\nCall <Bob>")
        XCTAssertEqual(html, "<p>Buy milk</p><p>Call &lt;Bob&gt;</p>")
    }

    func testChecklistLinesBecomeOneTriliumTodoList() {
        let html = QuickCaptureNoteBuilder.html(body: "Groceries\n☐ Eggs\n☑ Bread\nDone")
        XCTAssertTrue(html.hasPrefix("<p>Groceries</p><ul class=\"todo-list\">"))
        XCTAssertEqual(html.components(separatedBy: "<li>").count - 1, 2)
        XCTAssertTrue(html.contains("<span class=\"todo-list__label__description\">Eggs</span>"))
        XCTAssertTrue(html.contains("checked=\"checked\"><span class=\"todo-list__label__description\">Bread"))
        XCTAssertTrue(html.hasSuffix("</ul><p>Done</p>"))
    }

    func testEmptyNoteIsOneEmptyParagraph() {
        XCTAssertEqual(QuickCaptureNoteBuilder.html(body: "  \n"), "<p></p>")
    }

    func testClippedPageKeepsTitleLinkAndText() {
        let url = URL(string: "https://example.com/a?b=1&c=2")!
        let clip = PageClip(url: url, title: "A & B", paragraphs: ["First paragraph."])
        let html = QuickCaptureNoteBuilder.html(body: "", clip: clip)
        XCTAssertEqual(html, "<p><a href=\"https://example.com/a?b=1&amp;c=2\">A &amp; B</a></p><p>First paragraph.</p>")
    }

    func testPageParserPrefersArticleAndDropsShortParagraphs() {
        let page = """
        <html><head><title>Ignored</title><meta property="og:title" content="Real title"></head>
        <body><p>Menu paragraph that is outside the article and long enough to count.</p>
        <article><p>Hi</p><p>This paragraph is inside the article &amp; long enough to keep for sure.</p>
        <script>var x = "<p>not text</p>";</script></article></body></html>
        """
        let clip = PageClipper.parse(html: page, url: URL(string: "https://example.com")!)
        XCTAssertEqual(clip.title, "Real title")
        XCTAssertEqual(clip.paragraphs, ["This paragraph is inside the article & long enough to keep for sure."])
    }
}
