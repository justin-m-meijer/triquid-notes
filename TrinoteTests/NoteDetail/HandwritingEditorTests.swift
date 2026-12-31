import WebKit
import XCTest
@testable import Trinote

/// Loads the real `handwriting-editor.html` and checks that a Trilium 0.108 handwriting note comes back out
/// exactly as it went in, apart from the strokes drawn or erased here.
@MainActor
final class HandwritingEditorTests: XCTestCase {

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

    private var webView: WKWebView!
    private let waiter = LoadWaiter()
    private let sink = MessageSink()

    /// One of each kind of object, with fields and an object kind this build does not know, in Trilium's order.
    private let document = ##"{"version":2,"paper":"grid","layout":"pages","futureField":{"a":1},"objects":["##
        + ##"{"o":"image","id":"img1","at":1795889134672,"url":"api/attachments/LoMwFsC3bKaS/image/pyramid.svg","x":517.3,"y":25.7,"w":268,"h":167.5},"##
        + ##"{"o":"text","id":"txt1","x":16.8,"y":27.9,"w":477.9,"html":"<p>Hello <b>there</b></p>"},"##
        + ##"{"id":"s1","at":1795889295613,"c":"#4d99e6","w":3,"p":[1000,2000,128,50,0,0,50,0,0],"zz":"kept"},"##
        + ##"{"id":"h1","t":"h","c":"#ffd43b","w":15,"g":"h1","p":[1000,4000,128,500,0,0]},"##
        + ##"{"id":"h1-1","t":"h","c":"#ffd43b","w":15,"g":"h1","p":[2000,4000,128,500,0,0]},"##
        + ##"{"o":"note","id":"n1","noteId":"abc","x":100,"y":700,"w":300,"h":200},"##
        + ##"{"o":"sticker","id":"x1","emoji":"⭐"}"##
        + ##"]}"##

    override func tearDown() async throws {
        webView?.configuration.userContentController.removeAllScriptMessageHandlers()
        webView = nil
        try await super.tearDown()
    }

    private func loadPage() async throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "handwriting-editor", withExtension: "html"))
        let controller = WKUserContentController()
        for name in ["handwritingPageReady", "handwritingReady", "handwritingChanged", "handwritingTool"] {
            controller.add(sink, name: name)
        }
        let config = WKWebViewConfiguration()
        config.userContentController = controller
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 820, height: 1000), configuration: config)
        webView.navigationDelegate = waiter
        await withCheckedContinuation { continuation in
            waiter.continuation = continuation
            webView.loadFileURL(url, allowingReadAccessTo: Bundle.main.bundleURL)
        }
        self.webView = webView
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline {
            if try await call("return typeof window.handwriting === 'object';") as? Bool == true { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTFail("handwriting-editor.html never finished starting")
    }

    @discardableResult
    private func call(_ body: String, _ arguments: [String: Any] = [:]) async throws -> Any? {
        try await webView.callAsyncJavaScript(body, arguments: arguments, contentWorld: .page)
    }

    private func load(_ json: String, readOnly: Bool = false) async throws {
        try await call("window.handwriting.load(json, { readOnly: readOnly, dark: false });", ["json": json, "readOnly": readOnly])
    }

    private func data() async throws -> String {
        let value = try await call("return window.handwriting.getData();") as? String
        return try XCTUnwrap(value)
    }

    private func objects(_ json: String) throws -> [[String: Any]] {
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        return try XCTUnwrap(root["objects"] as? [[String: Any]])
    }

    func testAnUntouchedNoteSavesExactlyAsItWasRead() async throws {
        try await loadPage()
        try await load(document)
        let out = try await data()
        XCTAssertEqual(out, document)
    }

    func testANewStrokeIsAppendedAndEverythingElseKept() async throws {
        try await loadPage()
        try await load(document)
        // Three points in world units with Pencil pressure.
        try await call("window.handwriting._testStroke([100, 200, 0.5, 110.04, 205.06, 0.8, 120, 210, 1]);")
        let out = try await data()
        let saved = try objects(out)
        XCTAssertEqual(saved.count, 8)
        let original = try objects(document)
        for index in original.indices {
            XCTAssertEqual(NSDictionary(dictionary: saved[index]), NSDictionary(dictionary: original[index]), "object \(index)")
        }
        let stroke = saved[7]
        XCTAssertNil(stroke["o"])
        XCTAssertNil(stroke["c"], "ink in the text color leaves out c")
        XCTAssertNil(stroke["s"], "the pencil's own pressure: no s")
        XCTAssertEqual(stroke["w"] as? Double, 3)
        XCTAssertEqual((stroke["id"] as? String)?.count, 10)
        XCTAssertNotNil(stroke["at"] as? Double)
        // Tenths of a world unit and pressure in 0…255, each triple after the first as a difference.
        XCTAssertEqual(stroke["p"] as? [Int], [1000, 2000, 128, 100, 51, 76, 100, 49, 51])

        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(out.utf8)) as? [String: Any])
        XCTAssertEqual(root["version"] as? Int, 2)
        XCTAssertEqual(root["paper"] as? String, "grid")
        XCTAssertNotNil(root["futureField"], "a field this build does not know is written back")
        XCTAssertTrue(out.hasPrefix(#"{"version":2,"paper":"grid","layout":"pages","futureField":{"a":1},"objects":["#), out)
    }

    func testAFingerStrokeSimulatesPressure() async throws {
        try await loadPage()
        try await load(document)
        try await call("window.handwriting._testStroke([100, 200, 0.5, 110, 205, 0.5, 120, 210, 0.5], false);")
        let current = try await data()
        let stroke = try objects(current).last
        XCTAssertEqual(stroke?["s"] as? Int, 1)
    }

    func testErasingAStrokeDropsItAndUndoBringsItBack() async throws {
        try await loadPage()
        try await load(document)
        // s1 runs from (100, 200) to (110, 200).
        try await call("window.handwriting._testErase(105, 200);")
        var current = try await data()
        var ids = try objects(current).compactMap { $0["id"] as? String }
        XCTAssertFalse(ids.contains("s1"))
        XCTAssertTrue(ids.contains("img1") && ids.contains("txt1") && ids.contains("x1"))

        try await call("window.handwriting.undo();")
        current = try await data()
        ids = try objects(current).compactMap { $0["id"] as? String }
        XCTAssertTrue(ids.contains("s1"))

        try await call("window.handwriting.redo();")
        current = try await data()
        ids = try objects(current).compactMap { $0["id"] as? String }
        XCTAssertFalse(ids.contains("s1"))
    }

    func testErasingOnePieceOfACutHighlighterErasesAllItsPieces() async throws {
        try await loadPage()
        try await load(document)
        // The first piece of h1 runs from (100, 400) to (150, 400).
        try await call("window.handwriting._testErase(120, 400);")
        let current = try await data()
        let ids = try objects(current).compactMap { $0["id"] as? String }
        XCTAssertFalse(ids.contains("h1"))
        XCTAssertFalse(ids.contains("h1-1"))
        XCTAssertTrue(ids.contains("s1"))
    }

    func testErasingANewStrokeRemovesIt() async throws {
        try await loadPage()
        try await load(document)
        try await call("window.handwriting._testStroke([300, 300, 0.5, 340, 300, 0.5, 380, 300, 0.5]);")
        let withStroke = try await data()
        XCTAssertEqual(try objects(withStroke).count, 8)
        try await call("window.handwriting._testErase(340, 300);")
        let without = try await data()
        XCTAssertEqual(try objects(without).count, 7)
    }

    func testANewerFormatIsShownReadOnlyAndNeverRewritten() async throws {
        try await loadPage()
        let newer = #"{"version":3,"paper":"ruled","objects":[{"id":"s1","w":3,"p":[0,0,128,10,0,0]}],"newThing":true}"#
        try await load(newer)
        let readOnly = try await call("return window.handwriting._state.readOnly;") as? Bool
        XCTAssertEqual(readOnly, true)
        try await call("window.handwriting._testErase(0.5, 0);")
        let out = try await data()
        XCTAssertEqual(out, newer)
    }

    func testAnEmptyNoteGetsAValidDocument() async throws {
        try await loadPage()
        try await load("")
        try await call("window.handwriting._testStroke([10, 20, 0.5, 30, 40, 0.5]);")
        let out = try await data()
        XCTAssertTrue(HandwritingNote.isUsableDocument(out), out)
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(out.utf8)) as? [String: Any])
        XCTAssertEqual(root["version"] as? Int, 2)
        XCTAssertEqual(root["layout"] as? String, "pages")
        XCTAssertEqual(try objects(out).count, 1)
    }

    func testTheExportDrawsTheInkOfTheFirstPage() async throws {
        try await loadPage()
        try await load(document)
        let exported = try await call("return window.handwriting.exportSVG();") as? String
        let svg = try XCTUnwrap(exported)
        XCTAssertTrue(svg.hasPrefix("<svg xmlns=\"http://www.w3.org/2000/svg\""), svg)
        XCTAssertTrue(svg.contains("<path d=\"M"), svg)
        XCTAssertTrue(svg.contains("fill=\"#4d99e6\""), svg)
        XCTAssertTrue(svg.contains("prefers-color-scheme: dark"), svg)
    }

    func testATextBoxCannotRunScript() async throws {
        try await loadPage()
        let doc = #"{"version":2,"paper":"blank","layout":"pages","objects":[{"o":"text","id":"t","x":0,"y":0,"w":200,"html":"<img src=x onerror=\"window.pwned=1\"><script>window.pwned=2</script>"}]}"#
        try await load(doc)
        try await Task.sleep(for: .milliseconds(200))
        let pwned = try await call("return window.pwned ?? null;") as? Int
        XCTAssertNil(pwned)
    }

    func testUsableDocumentCheck() {
        XCTAssertTrue(HandwritingNote.isUsableDocument(#"{"version":2,"objects":[]}"#))
        XCTAssertFalse(HandwritingNote.isUsableDocument(""))
        XCTAssertFalse(HandwritingNote.isUsableDocument("{}"))
        XCTAssertFalse(HandwritingNote.isUsableDocument(#"{"objects":{}}"#))
    }

    func testHandwritingIsACodeNoteOfItsMime() {
        XCTAssertTrue(HandwritingNote.isHandwriting(type: .code, mime: "application/vnd.triliumnotes.handwriting+json"))
        XCTAssertFalse(HandwritingNote.isHandwriting(type: .code, mime: "text/plain"))
        XCTAssertFalse(HandwritingNote.isHandwriting(type: .text, mime: "application/vnd.triliumnotes.handwriting+json"))
    }
}
