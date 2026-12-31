import Foundation

/// One change the code editor makes in place of what was typed: replace `range` (UTF-16, in the old text) with
/// `replacement`, then select `selection` (in the new text).
struct CodeEdit: Equatable {
    var range: NSRange
    var replacement: String
    var selection: NSRange
}

/// Editing help for code notes: indentation on Return, Tab / Shift-Tab, closing brackets and the keys above the
/// keyboard. Plain functions on the text, so they can be tested without a text view.
enum CodeEditing {
    private static let openers: [Character: Character] = ["{": "}", "[": "]", "(": ")"]
    private static let closers: Set<String> = ["}", "]", ")"]

    /// One level of indentation for the language: two spaces where that is the custom (CSS, markup, JSON,
    /// JavaScript), four elsewhere.
    static func indentUnit(for mime: String) -> String {
        let m = mime.lowercased()
        let twoSpaces = ["css", "scss", "sass", "less", "html", "xml", "svg", "json", "yaml", "javascript", "typescript", "jsx", "tsx", "vue"]
        return twoSpaces.contains(where: { m.contains($0) }) ? "  " : "    "
    }

    /// The keys above the keyboard: what the language needs that the iOS keyboard hides behind its number pages.
    static func accessoryKeys(for mime: String) -> [String] {
        let m = mime.lowercased()
        if m.contains("css") || m.contains("less") {
            return ["{", "}", ":", ";", "#", ".", "-", "(", ")", "\"", "'", "/", "*", "@", "!", "%", ">", ","]
        }
        if m.contains("json") {
            return ["{", "}", "[", "]", ":", ",", "\"", "-", "."]
        }
        if m.contains("html") || m.contains("xml") || m.contains("svg") {
            return ["<", ">", "/", "=", "\"", "'", "!", "-", "&", ";", "#", "{", "}"]
        }
        if m.contains("markdown") {
            return ["#", "*", "_", "-", "`", "[", "]", "(", ")", ">", "|", "!"]
        }
        return ["{", "}", "(", ")", "[", "]", "<", ">", "=", "\"", "'", ";", ":", ".", ",", "/", "\\", "|", "&", "+", "-", "*", "#", "_", "$"]
    }

    /// Return: the new line starts at the current line's indentation, one level deeper after an opening bracket.
    /// Between a bracket pair (`{|}`) the closing bracket moves to its own line.
    static func newline(in text: NSString, selection: NSRange, unit: String) -> CodeEdit {
        let caret = selection.location
        let line = text.lineRange(for: NSRange(location: caret, length: 0))
        let indent = leadingWhitespace(of: text, lineStart: line.location, limit: caret)

        let before = lastNonSpace(in: text, from: line.location, to: caret)
        let after = firstNonSpace(in: text, from: NSMaxRange(selection))
        let opens = before.flatMap { openers[$0] }

        var replacement = "\n" + indent
        var caretOffset: Int
        if let closer = opens {
            replacement += unit
            caretOffset = (replacement as NSString).length
            if after == closer {
                replacement += "\n" + indent
            }
        } else {
            caretOffset = (replacement as NSString).length
        }
        return CodeEdit(range: selection, replacement: replacement, selection: NSRange(location: caret + caretOffset, length: 0))
    }

    /// A closing bracket typed at the start of an indented line steps back one level, so `}` lines up with the
    /// line that opened it. `nil` when it should simply be typed.
    static func closingBracket(_ typed: String, in text: NSString, selection: NSRange, unit: String) -> CodeEdit? {
        guard closers.contains(typed), selection.length == 0 else { return nil }
        let caret = selection.location
        let line = text.lineRange(for: NSRange(location: caret, length: 0))
        let beforeCaret = text.substring(with: NSRange(location: line.location, length: caret - line.location))
        guard !beforeCaret.isEmpty, beforeCaret.allSatisfy({ $0 == " " || $0 == "\t" }) else { return nil }
        let remove: Int
        if beforeCaret.hasSuffix("\t") {
            remove = 1
        } else if beforeCaret.hasSuffix(unit) {
            remove = (unit as NSString).length
        } else {
            return nil
        }
        let start = caret - remove
        return CodeEdit(range: NSRange(location: start, length: remove), replacement: typed, selection: NSRange(location: start + 1, length: 0))
    }

    /// Tab indents, Shift-Tab outdents. With nothing selected Tab inserts one level at the caret; with a selection
    /// (or for Shift-Tab) every line touched moves and stays selected.
    static func indent(in text: NSString, selection: NSRange, unit: String, outdent: Bool) -> CodeEdit? {
        if !outdent, selection.length == 0 {
            return CodeEdit(range: selection, replacement: unit, selection: NSRange(location: selection.location + (unit as NSString).length, length: 0))
        }
        let block = text.lineRange(for: selection)
        let original = text.substring(with: block)
        var lines = original.components(separatedBy: "\n")
        // A block that ends in a newline gives an empty last piece: that is the next line, not part of the block.
        let endsWithNewline = original.hasSuffix("\n")
        let count = endsWithNewline ? lines.count - 1 : lines.count

        var firstLineDelta = 0
        for i in 0..<count {
            let before = lines[i]
            if outdent {
                lines[i] = removeOneLevel(from: before, unit: unit)
            } else if !before.isEmpty {
                lines[i] = unit + before
            }
            if i == 0 { firstLineDelta = (lines[i] as NSString).length - (before as NSString).length }
        }
        let replacement = lines.joined(separator: "\n")
        guard replacement != original else { return nil }

        let newSelection: NSRange
        if selection.length == 0 {
            // Shift-Tab with only a caret: it moves with its line, never before the line start.
            newSelection = NSRange(location: max(block.location, selection.location + firstLineDelta), length: 0)
        } else {
            let length = (replacement as NSString).length - (endsWithNewline ? 1 : 0)
            newSelection = NSRange(location: block.location, length: max(0, length))
        }
        return CodeEdit(range: block, replacement: replacement, selection: newSelection)
    }

    // MARK: - Helpers

    private static func removeOneLevel(from line: String, unit: String) -> String {
        if line.hasPrefix("\t") { return String(line.dropFirst()) }
        let spaces = line.prefix(while: { $0 == " " }).count
        return String(line.dropFirst(min(spaces, unit.count)))
    }

    private static func leadingWhitespace(of text: NSString, lineStart: Int, limit: Int) -> String {
        var end = lineStart
        while end < limit {
            let c = text.character(at: end)
            guard c == 0x20 || c == 0x09 else { break }
            end += 1
        }
        return text.substring(with: NSRange(location: lineStart, length: end - lineStart))
    }

    private static func lastNonSpace(in text: NSString, from start: Int, to end: Int) -> Character? {
        var i = end - 1
        while i >= start {
            let c = text.character(at: i)
            if c != 0x20 && c != 0x09 { return Character(UnicodeScalar(c) ?? " ") }
            i -= 1
        }
        return nil
    }

    private static func firstNonSpace(in text: NSString, from start: Int) -> Character? {
        var i = start
        while i < text.length {
            let c = text.character(at: i)
            if c == 0x0A { return nil }
            if c != 0x20 && c != 0x09 { return Character(UnicodeScalar(c) ?? " ") }
            i += 1
        }
        return nil
    }
}
