import SwiftUI
import XCTest
@testable import Trinote

@MainActor
final class CodeSyntaxHighlighterTests: XCTestCase {
    func testHighlightJSLanguageMapsCommonMimes() {
        XCTAssertEqual(CodeSyntaxHighlighter.highlightJSLanguage(for: "text/x-swift"), "swift")
        XCTAssertEqual(CodeSyntaxHighlighter.highlightJSLanguage(for: "text/javascript"), "javascript")
        XCTAssertEqual(CodeSyntaxHighlighter.highlightJSLanguage(for: "application/javascript;env=backend"), "javascript")
        XCTAssertEqual(CodeSyntaxHighlighter.highlightJSLanguage(for: "application/typescript"), "typescript")
        XCTAssertEqual(CodeSyntaxHighlighter.highlightJSLanguage(for: "text/x-python"), "python")
        XCTAssertEqual(CodeSyntaxHighlighter.highlightJSLanguage(for: "application/json"), "json")
        XCTAssertEqual(CodeSyntaxHighlighter.highlightJSLanguage(for: "text/x-c++src"), "cpp")
        XCTAssertEqual(CodeSyntaxHighlighter.highlightJSLanguage(for: "text/x-sh"), "bash")
        XCTAssertEqual(CodeSyntaxHighlighter.highlightJSLanguage(for: "text/x-markdown"), "markdown")
        XCTAssertNil(CodeSyntaxHighlighter.highlightJSLanguage(for: "text/plain"))
    }

    func testAttributedStringKeepsPlainTextForUnsupportedMime() {
        let code = "hello world"
        let attr = CodeSyntaxHighlighter.attributedString(code: code, mime: "text/plain", darkMode: false)
        XCTAssertEqual(attr.string, code)
    }

    func testAttributedStringHighlightsSwift() {
        let code = "func hello() {\n  print(\"hi\")\n}"
        let attr = CodeSyntaxHighlighter.attributedString(code: code, mime: "text/x-swift", darkMode: false)
        XCTAssertEqual(attr.string, code)
        // Highlighted output should carry more than a single uniform color run for typical Swift.
        var colorRuns = 0
        attr.enumerateAttribute(.foregroundColor, in: NSRange(location: 0, length: attr.length)) { value, _, _ in
            if value != nil { colorRuns += 1 }
        }
        XCTAssertGreaterThan(colorRuns, 1)
    }

    func testVeryLongCodeIsNotHighlighted() {
        let line = ".card { color: #333; margin: 0 auto; }\n"
        let code = String(repeating: line, count: CodeSyntaxHighlighter.maxHighlightedLength / line.utf16.count + 1)
        let attributed = CodeSyntaxHighlighter.attributedString(code: code, mime: "text/css", darkMode: false)
        var colorRuns = 0
        attributed.enumerateAttribute(.foregroundColor, in: NSRange(location: 0, length: attributed.length)) { _, _, _ in
            colorRuns += 1
        }
        XCTAssertEqual(colorRuns, 1, "Code this long stays plain, so highlight.js can't hold up the screen")
    }

    /// A `.css` file note froze an iPad for good (1.4 build 131) while its text was laid out as one SwiftUI `Text`.
    func testLargeTextFileBodyLaysOutQuickly() {
        let rule = ".sidebar-item-with-a-long-name > .title:hover { background: linear-gradient(to right, #fafafa, #e0e0e0); border-radius: 6px; }\n"
        let css = String(repeating: rule, count: 1500)
        let host = UIHostingController(rootView: ScrollView { CodeTextBody(content: css, mime: "text/css") })
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 1024, height: 1366))
        window.rootViewController = host
        window.makeKeyAndVisible()
        let start = Date()
        for width in [1024.0, 700.0, 1024.0] {
            window.frame.size.width = width
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
        }
        let elapsed = Date().timeIntervalSince(start)
        XCTAssertLessThan(elapsed, 5, "Laying out a large text file took \(elapsed) s")
        window.isHidden = true
    }
}
