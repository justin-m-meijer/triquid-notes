import WebKit
import XCTest
@testable import Trinote

/// Loads the real `editor.html` and checks that what TipTap has no stock schema for comes back out of the editor
/// unchanged: Trilium's block link previews and to-do task states used to be erased on save.
@MainActor
final class EditorRoundTripTests: XCTestCase {

    private final class LoadWaiter: NSObject, WKNavigationDelegate {
        var continuation: CheckedContinuation<Void, Never>?
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            continuation?.resume()
            continuation = nil
        }
    }

    private final class MessageSink: NSObject, WKScriptMessageHandler {
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {}
    }

    private static let messageNames = [
        "editorReady", "contentChanged", "pickImage", "editorScroll", "editorTypingActivity", "tableToolsVisible",
        "requestSave", "editorRequest", "debugLog", "pasteImageRequest", "insertToolsAtTopChanged", "formatState",
    ]

    private var webView: WKWebView!
    private let waiter = LoadWaiter()
    private let sink = MessageSink()

    override func tearDown() async throws {
        webView?.configuration.userContentController.removeAllScriptMessageHandlers()
        webView = nil
        try await super.tearDown()
    }

    private func loadEditor() async throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "editor", withExtension: "html"))
        let controller = WKUserContentController()
        for name in Self.messageNames { controller.add(sink, name: name) }
        let config = WKWebViewConfiguration()
        config.userContentController = controller
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 800), configuration: config)
        webView.navigationDelegate = waiter
        await withCheckedContinuation { continuation in
            waiter.continuation = continuation
            webView.loadFileURL(url, allowingReadAccessTo: Bundle.main.bundleURL)
        }
        self.webView = webView
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline {
            let ready = try await call("return typeof window.editorBridge === 'object' && typeof editor === 'object';") as? Bool
            if ready == true { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTFail("editor.html never finished starting")
    }

    private func call(_ body: String, _ arguments: [String: Any] = [:]) async throws -> Any? {
        try await webView.callAsyncJavaScript(body, arguments: arguments, contentWorld: .page)
    }

    private func roundTrip(_ html: String) async throws -> String {
        let result = try await call("editorBridge.setContent(html); return editorBridge.getContent();", ["html": html])
        return try XCTUnwrap(result as? String)
    }

    private func item(_ text: String, li: String = "<li>", checked: Bool = false) -> String {
        "\(li)<label class=\"todo-list__label\"><input type=\"checkbox\" disabled=\"disabled\"\(checked ? " checked=\"checked\"" : "")>"
            + "<span class=\"todo-list__label__description\">\(text)</span></label></li>"
    }

    func testBlockLinkPreviewsSurviveTheEditor() async throws {
        try await loadEditor()
        let card = #"<section class="link-embed" data-url="https://example.com/post" data-embed-type="opengraph" data-title="A post" data-description="About &amp; more" data-image="api/attachments/abc/image/x.png"></section>"#
        let video = #"<section class="link-embed" data-url="https://www.youtube.com/watch?v=abc" data-embed-type="youtube" data-title="A video"></section>"#
        let typeless = #"<section class="link-embed" data-url="https://example.com/"></section>"#

        let out = try await roundTrip("<p>before</p>\(card)<p>between</p>\(video)\(typeless)<p>after</p>")

        XCTAssertTrue(out.contains(card), out)
        XCTAssertTrue(out.contains(video), out)
        XCTAssertTrue(out.contains(typeless), out)
    }

    func testIncludedNotesStillParseAsIncludes() async throws {
        try await loadEditor()
        let out = try await roundTrip(#"<section class="include-note" data-note-id="abc" data-box-size="medium"></section>"#)
        XCTAssertTrue(out.contains(#"class="include-note""#), out)
        XCTAssertFalse(out.contains("link-embed"), out)
    }

    func testTheEditorDrawsACardForABlockPreview() async throws {
        try await loadEditor()
        let html = #"<section class="link-embed" data-url="https://example.com/" data-title="A post"></section>"#
        let drawn = try await call("""
        editorBridge.setContent(html);
        const card = document.querySelector('.tiptap .trinote-link-embed-title');
        return card ? card.textContent : null;
        """, ["html": html]) as? String
        XCTAssertEqual(drawn, "A post")
    }

    func testTaskStatesSurviveTheEditor() async throws {
        try await loadEditor()
        let html = "<ul class=\"todo-list\">"
            + item("plain")
            + item("done", checked: true)
            + item("doing", li: "<li data-trilium-task-state=\"doing\" title=\"Doing\">")
            + item("custom", li: "<li data-trilium-task-state=\"_wontdo\" title=\"Won't do\">", checked: true)
            + "</ul>"

        let out = try await roundTrip(html)

        XCTAssertTrue(out.contains("data-trilium-task-state=\"doing\""), out)
        XCTAssertTrue(out.contains("title=\"Doing\""), out)
        XCTAssertTrue(out.contains("data-trilium-task-state=\"_wontdo\""), out)
        XCTAssertTrue(out.contains("title=\"Won't do\""), out)
        XCTAssertEqual(out.components(separatedBy: "data-trilium-task-state").count - 1, 2, out)
        XCTAssertEqual(out.components(separatedBy: "checked=\"checked\"").count - 1, 2, out)
    }

    func testAStateOnTheCheckboxMovesToTheItem() async throws {
        try await loadEditor()
        let html = "<ul class=\"todo-list\"><li><label class=\"todo-list__label\">"
            + "<input type=\"checkbox\" disabled=\"disabled\" data-trilium-task-state=\"maybe\">"
            + "<span class=\"todo-list__label__description\">a</span></label></li></ul>"
        let out = try await roundTrip(html)
        XCTAssertTrue(out.contains("<li data-trilium-task-state=\"maybe\""), out)
    }

    func testATapEndsTheState() async throws {
        try await loadEditor()
        let html = "<ul class=\"todo-list\">" + item("a", li: "<li data-trilium-task-state=\"doing\" title=\"Doing\">") + "</ul>"
        let result = try await call("""
        editorBridge.setContent(html);
        document.querySelector('.tiptap ul[data-type="taskList"] > li > label input[type="checkbox"]').click();
        return editorBridge.getContent();
        """, ["html": html])
        let out = try XCTUnwrap(result as? String)
        XCTAssertFalse(out.contains("data-trilium-task-state"), out)
        XCTAssertTrue(out.contains("checked=\"checked\""), out)
    }

    // MARK: - Trilium 0.108 markup

    /// Links to a heading or paragraph (`?block=<id>`) point at `data-trilium-block-id`; an edit here must keep it.
    func testBlockIdsSurviveTheEditor() async throws {
        try await loadEditor()
        let out = try await roundTrip(
            #"<h2 data-trilium-block-id="h1abc">Title</h2><p data-trilium-block-id="p2xyz">Body</p><ul><li data-trilium-block-id="li3">One</li></ul>"#
        )
        XCTAssertTrue(out.contains(#"data-trilium-block-id="h1abc""#), out)
        XCTAssertTrue(out.contains(#"data-trilium-block-id="p2xyz""#), out)
        XCTAssertTrue(out.contains(#"data-trilium-block-id="li3""#), out)
    }

    func testATableKeepsItsBlockIdOnTheFigure() async throws {
        try await loadEditor()
        let out = try await roundTrip(
            #"<figure class="table" data-trilium-block-id="t1"><table><tbody><tr><td>a</td></tr></tbody></table></figure>"#
        )
        XCTAssertTrue(out.contains(#"<figure class="table" data-trilium-block-id="t1">"#), out)
        XCTAssertFalse(out.contains(#"<table data-trilium-block-id"#), out)
    }

    func testASplitHeadingDoesNotCopyItsBlockId() async throws {
        try await loadEditor()
        let html = try await call("""
            editorBridge.setContent('<p data-trilium-block-id="p1">abcdef</p>');
            editor.commands.setTextSelection(4);
            editor.commands.splitBlock();
            return editorBridge.getContent();
            """) as? String
        let out = try XCTUnwrap(html)
        XCTAssertEqual(out.components(separatedBy: "data-trilium-block-id=\"p1\"").count - 1, 1, out)
    }

    func testCollapsedHeadingsSurviveTheEditor() async throws {
        try await loadEditor()
        let out = try await roundTrip(#"<h3 data-trilium-collapsed="true">Hidden part</h3><p>under it</p>"#)
        XCTAssertTrue(out.contains(#"data-trilium-collapsed="true""#), out)
        XCTAssertTrue(out.contains("under it"), out)
    }

    func testAsideBlocksSurviveTheEditor() async throws {
        try await loadEditor()
        let aside = #"<aside data-position="wrap-right" style="background-color:#555555;--aside-width:12em;"><p>Side note</p><ul><li>point</li></ul></aside>"#
        let out = try await roundTrip("<p>main</p>\(aside)<p>after</p>")
        XCTAssertTrue(out.contains(#"data-position="wrap-right""#), out)
        XCTAssertTrue(out.contains("background-color:#555555"), out)
        XCTAssertTrue(out.contains("--aside-width:12em"), out)
        XCTAssertTrue(out.contains("<aside"), out)
        XCTAssertTrue(out.contains("Side note"), out)
        XCTAssertFalse(out.contains("admonition"), out)
    }

    func testAdmonitionsStayCallouts() async throws {
        try await loadEditor()
        let out = try await roundTrip(#"<aside class="admonition tip"><p>Tip</p></aside>"#)
        XCTAssertTrue(out.contains(#"<aside class="admonition tip">"#), out)
        XCTAssertFalse(out.contains("data-position"), out)
    }

    func testMulticolumnLayoutsSurviveTheEditor() async throws {
        try await loadEditor()
        let html = #"<div class="trilium-multicolumn-layout" data-trilium-column-ratios="1-3"><div class="trilium-multicolumn-column"><p>left</p></div><div class="trilium-multicolumn-column"><p>right</p></div></div>"#
        let out = try await roundTrip(html)
        XCTAssertTrue(out.contains(#"data-trilium-column-ratios="1-3""#), out)
        XCTAssertEqual(out.components(separatedBy: #"class="trilium-multicolumn-column""#).count - 1, 2, out)
        XCTAssertTrue(out.contains("left") && out.contains("right"), out)
    }
}
