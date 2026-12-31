import XCTest
@testable import Trinote

@MainActor
final class NoteAIToolsTests: XCTestCase {
    func testClipSummaryGoesAboveTheArticle() {
        var clip = PageClip(url: URL(string: "https://example.com/a")!, title: "A", paragraphs: ["First paragraph of the article, long enough to keep."])
        clip.summary = "Short & sweet."
        let html = QuickCaptureNoteBuilder.html(body: "", clip: clip)
        let summary = html.range(of: "Short &amp; sweet.")
        let article = html.range(of: "First paragraph")
        XCTAssertNotNil(summary)
        XCTAssertNotNil(article)
        XCTAssertLessThan(summary!.lowerBound, article!.lowerBound)
    }

    func testClipWithoutSummaryHasNoQuote() {
        let clip = PageClip(url: URL(string: "https://example.com/a")!, title: "A", paragraphs: ["Text"])
        XCTAssertFalse(QuickCaptureNoteBuilder.html(body: "", clip: clip).contains("<blockquote>"))
    }

    func testChecklistItemsAreReadFromTheNote() {
        let html = #"<ul class="todo-list"><li><label class="todo-list__label"><input type="checkbox"><span class="todo-list__label__description">Update chip <b>contrast</b></span></label></li></ul>"#
        XCTAssertEqual(NoteSummaryModel.checklistItems(inHTML: html), ["Update chip contrast"])
    }

    func testNormalizedIgnoresCaseAccentsAndPunctuation() {
        XCTAssertEqual(NoteSummaryModel.normalized("Café opruimen."), NoteSummaryModel.normalized("cafe opruimen"))
    }
}
