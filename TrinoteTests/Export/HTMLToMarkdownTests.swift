import XCTest
@testable import Trinote

final class HTMLToMarkdownTests: XCTestCase {
    private let converter = HTMLToMarkdown()

    func testHeadingsParagraphsAndInline() {
        let html = "<h2>Plan</h2><p>Buy <strong>milk</strong> and <em>eggs</em>, not <s>bread</s>. Run <code>make</code>.</p><p>Second&nbsp;line &amp; more</p>"
        XCTAssertEqual(converter.convert(html), "## Plan\n\nBuy **milk** and *eggs*, not ~~bread~~. Run `make`.\n\nSecond line & more\n")
    }

    func testNestedListsAndNumbering() {
        let html = "<ul><li>One<ul><li>One.a</li></ul></li><li>Two</li></ul><ol start=\"3\"><li><p>Three</p></li><li>Four</li></ol>"
        XCTAssertEqual(converter.convert(html), "- One\n   - One.a\n- Two\n\n3. Three\n4. Four\n")
    }

    func testTriliumTodoList() {
        let html = """
            <ul class="todo-list"><li><label class="todo-list__label"><input type="checkbox" checked="checked" disabled="disabled"><span class="todo-list__label__description">Done</span></label></li>\
            <li><label class="todo-list__label"><input type="checkbox" disabled="disabled"><span class="todo-list__label__description">Open</span></label></li></ul>
            """
        XCTAssertEqual(converter.convert(html), "- [x] Done\n- [ ] Open\n")
    }

    func testCodeBlockKeepsWhitespaceAndLanguage() {
        let html = "<pre><code class=\"language-text-x-python\">def f():\n    return 1 &lt; 2</code></pre><p>after</p>"
        XCTAssertEqual(converter.convert(html), "```python\ndef f():\n    return 1 < 2\n```\n\nafter\n")
    }

    func testQuoteLinksAndImages() {
        let html = "<blockquote><p>Quoted <a href=\"https://example.com/a b\">site</a></p></blockquote><p><img src=\"api/images/abc/pic.png\" alt=\"Pic\"></p>"
        XCTAssertEqual(converter.convert(html), "> Quoted [site](https://example.com/a%20b)\n\n![Pic](api/images/abc/pic.png)\n")
    }

    func testInternalLinksAndImagesAreResolved() {
        var converter = HTMLToMarkdown()
        converter.resolveNoteLink = { $0 == "xyz" ? "Other%20note.md" : nil }
        converter.resolveImage = { _ in "_assets/pic.png" }
        let html = "<p><a class=\"reference-link\" href=\"#root/abc/xyz\">Other note</a> <img src=\"api/images/1/pic.png\"></p>"
        XCTAssertEqual(converter.convert(html), "[Other note](Other%20note.md) ![](_assets/pic.png)\n")
    }

    func testTable() {
        let html = "<figure class=\"table\"><table><thead><tr><th>Name</th><th>Qty</th></tr></thead><tbody><tr><td>Milk</td><td>2</td></tr><tr><td>A|B</td></tr></tbody></table></figure>"
        XCTAssertEqual(converter.convert(html), "| Name | Qty |\n| --- | --- |\n| Milk | 2 |\n| A\\|B |  |\n")
    }

    func testEscapesMarkdownCharactersInText() {
        XCTAssertEqual(converter.convert("<p>2*3 = 6 and [x]</p>"), "2\\*3 = 6 and \\[x\\]\n")
    }

    func testInlineCodeIsLiteral() {
        XCTAssertEqual(converter.convert("<p>Use <code>my_var*2</code> here</p>"), "Use `my_var*2` here\n")
    }

    func testEscapedHTMLStaysText() {
        XCTAssertEqual(converter.convert("<p>Write &lt;div&gt; and &amp;amp;</p>"), "Write \\<div> and \\&amp;\n")
    }

    func testScriptsAndCommentsAreDropped() {
        XCTAssertEqual(converter.convert("<p>a<!-- hidden --></p><script>alert(1)</script><p>b<br>c</p>"), "a\n\nb\\\nc\n")
    }
}
