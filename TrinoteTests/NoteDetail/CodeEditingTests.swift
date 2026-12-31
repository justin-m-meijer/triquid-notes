import XCTest
@testable import Trinote

final class CodeEditingTests: XCTestCase {
    private func apply(_ edit: CodeEdit, to text: String) -> String {
        (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
    }

    private func caret(_ location: Int) -> NSRange { NSRange(location: location, length: 0) }

    // MARK: - Return

    func testReturnKeepsTheLineIndent() {
        let text = "a {\n  color: red;"
        let edit = CodeEditing.newline(in: text as NSString, selection: caret((text as NSString).length), unit: "  ")
        XCTAssertEqual(apply(edit, to: text), "a {\n  color: red;\n  ")
        XCTAssertEqual(edit.selection, caret((apply(edit, to: text) as NSString).length))
    }

    func testReturnAfterOpeningBraceIndentsOneLevel() {
        let text = ".card {"
        let edit = CodeEditing.newline(in: text as NSString, selection: caret(7), unit: "  ")
        XCTAssertEqual(apply(edit, to: text), ".card {\n  ")
        XCTAssertEqual(edit.selection, caret(10))
    }

    func testReturnBetweenBracesPutsTheClosingBraceOnItsOwnLine() {
        let text = "  .card {}"
        let edit = CodeEditing.newline(in: text as NSString, selection: caret(9), unit: "  ")
        XCTAssertEqual(apply(edit, to: text), "  .card {\n    \n  }")
        XCTAssertEqual(edit.selection, caret(14))
    }

    func testReturnOnAnEmptyLineAddsNoIndent() {
        let text = "a\n"
        let edit = CodeEditing.newline(in: text as NSString, selection: caret(2), unit: "    ")
        XCTAssertEqual(apply(edit, to: text), "a\n\n")
    }

    // MARK: - Closing brackets

    func testClosingBraceStepsBackOneLevel() {
        let text = "a {\n  b;\n  "
        let edit = CodeEditing.closingBracket("}", in: text as NSString, selection: caret((text as NSString).length), unit: "  ")
        XCTAssertNotNil(edit)
        XCTAssertEqual(apply(edit!, to: text), "a {\n  b;\n}")
        XCTAssertEqual(edit!.selection, caret((apply(edit!, to: text) as NSString).length))
    }

    func testClosingBraceAfterCodeIsTypedNormally() {
        let text = "a { b; "
        XCTAssertNil(CodeEditing.closingBracket("}", in: text as NSString, selection: caret(7), unit: "  "))
        XCTAssertNil(CodeEditing.closingBracket(";", in: "  " as NSString, selection: caret(2), unit: "  "))
    }

    // MARK: - Tab

    func testTabWithoutSelectionInsertsOneLevel() {
        let edit = CodeEditing.indent(in: "ab" as NSString, selection: caret(1), unit: "    ", outdent: false)
        XCTAssertEqual(apply(edit!, to: "ab"), "a    b")
        XCTAssertEqual(edit!.selection, caret(5))
    }

    func testTabIndentsEverySelectedLineAndKeepsThemSelected() {
        let text = "a\nb\n\nc\nd"
        // Select from inside "a" to inside "c".
        let edit = CodeEditing.indent(in: text as NSString, selection: NSRange(location: 0, length: 6), unit: "  ", outdent: false)
        XCTAssertEqual(apply(edit!, to: text), "  a\n  b\n\n  c\nd")
        XCTAssertEqual(edit!.selection, NSRange(location: 0, length: 12))
    }

    func testShiftTabOutdentsAndMovesTheCaretWithItsLine() {
        let text = "x\n    y"
        let edit = CodeEditing.indent(in: text as NSString, selection: caret(7), unit: "  ", outdent: true)
        XCTAssertEqual(apply(edit!, to: text), "x\n  y")
        XCTAssertEqual(edit!.selection, caret(5))
    }

    func testShiftTabOnUnindentedTextChangesNothing() {
        XCTAssertNil(CodeEditing.indent(in: "a\nb" as NSString, selection: NSRange(location: 0, length: 3), unit: "  ", outdent: true))
    }

    // MARK: - Language

    func testIndentUnitAndKeysFollowTheLanguage() {
        XCTAssertEqual(CodeEditing.indentUnit(for: "text/css"), "  ")
        XCTAssertEqual(CodeEditing.indentUnit(for: "text/x-python"), "    ")
        XCTAssertTrue(CodeEditing.accessoryKeys(for: "text/css").starts(with: ["{", "}", ":", ";"]))
        XCTAssertTrue(CodeEditing.accessoryKeys(for: "text/html").contains("<"))
    }
}
