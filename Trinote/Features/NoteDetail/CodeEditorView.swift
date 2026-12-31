import SwiftUI
import UIKit

/// The editor for code notes: monospaced, colored as you type, no autocorrect or smart quotes, indentation that
/// follows the code (Return, Tab / Shift-Tab, closing brackets) and a row of the language's keys above the keyboard.
struct CodeEditorView: UIViewRepresentable {
    @Binding var text: String
    let mime: String
    /// Room at the bottom for the floating save chip.
    var bottomInset: CGFloat = 0
    /// Scroll position (0 at the top) and whether there is anything to scroll, for the save chip.
    var onScroll: ((CGFloat, Bool) -> Void)?

    /// Past this length colors are applied once when the note opens, not again while typing (highlight.js runs on
    /// the main thread and would hold up the keyboard).
    static let maxLiveHighlightLength = 40_000

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> CodeEditorTextView {
        let tv = CodeEditorTextView()
        let coordinator = context.coordinator
        tv.delegate = coordinator
        tv.font = CodeEditorTextView.codeFont
        tv.textColor = .label
        tv.backgroundColor = .clear
        tv.autocorrectionType = .no
        tv.autocapitalizationType = .none
        tv.smartQuotesType = .no
        tv.smartDashesType = .no
        tv.smartInsertDeleteType = .no
        tv.spellCheckingType = .no
        tv.dataDetectorTypes = []
        tv.keyboardType = .asciiCapable
        tv.alwaysBounceVertical = true
        tv.keyboardDismissMode = .interactive
        tv.isFindInteractionEnabled = true
        tv.textContainerInset = UIEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)
        tv.typingAttributes = CodeEditorTextView.plainAttributes
        tv.onIndent = { [weak coordinator] outdent in coordinator?.indent(outdent: outdent) }
        #if !targetEnvironment(macCatalyst)
        tv.inputAccessoryView = CodeKeyBar(keys: CodeEditing.accessoryKeys(for: mime)) { [weak coordinator] action in
            coordinator?.keyBar(action)
        }
        #endif
        coordinator.textView = tv
        tv.text = text
        coordinator.highlight(force: true)
        applyInsets(tv)
        return tv
    }

    func updateUIView(_ tv: CodeEditorTextView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        applyInsets(tv)
        let dark = context.environment.colorScheme == .dark
        if tv.text != text {
            // Replaced from outside (reload, sync): keep the caret where it can stay.
            let selection = tv.selectedRange
            tv.text = text
            let length = (text as NSString).length
            tv.selectedRange = NSRange(location: min(selection.location, length), length: 0)
            coordinator.highlight(force: true)
        } else if coordinator.lastDarkMode != dark {
            coordinator.highlight(force: true)
        }
    }

    private func applyInsets(_ tv: UITextView) {
        guard tv.contentInset.bottom != bottomInset else { return }
        tv.contentInset.bottom = bottomInset
        tv.verticalScrollIndicatorInsets.bottom = bottomInset
    }

    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: CodeEditorView
        weak var textView: CodeEditorTextView?
        var lastDarkMode: Bool?
        private var highlightTask: Task<Void, Never>?
        private var applyingEdit = false

        init(parent: CodeEditorView) {
            self.parent = parent
        }

        private var unit: String { CodeEditing.indentUnit(for: parent.mime) }

        // MARK: Typing

        func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
            guard !applyingEdit else { return true }
            let current = textView.text as NSString? ?? ""
            if text == "\n" {
                apply(CodeEditing.newline(in: current, selection: range, unit: unit))
                return false
            }
            if let edit = CodeEditing.closingBracket(text, in: current, selection: range, unit: unit) {
                apply(edit)
                return false
            }
            return true
        }

        func textViewDidChange(_ textView: UITextView) {
            textDidChange()
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            let offset = scrollView.contentOffset.y + scrollView.adjustedContentInset.top
            let scrollable = scrollView.contentSize.height > scrollView.bounds.height - scrollView.adjustedContentInset.top - scrollView.adjustedContentInset.bottom
            parent.onScroll?(offset, scrollable)
        }

        func indent(outdent: Bool) {
            guard let tv = textView, let edit = CodeEditing.indent(in: tv.text as NSString, selection: tv.selectedRange, unit: unit, outdent: outdent) else { return }
            apply(edit)
        }

        func keyBar(_ action: CodeKeyBar.Action) {
            guard let tv = textView else { return }
            switch action {
            case .insert(let key):
                // Goes through `shouldChangeTextIn`, so a closing bracket steps back like a typed one.
                tv.insertText(key)
            case .indent:
                indent(outdent: false)
            case .outdent:
                indent(outdent: true)
            case .dismiss:
                tv.resignFirstResponder()
            }
        }

        /// Makes the change through the text input system, so Undo takes it back as one step.
        private func apply(_ edit: CodeEdit) {
            guard let tv = textView,
                  let start = tv.position(from: tv.beginningOfDocument, offset: edit.range.location),
                  let end = tv.position(from: start, offset: edit.range.length),
                  let range = tv.textRange(from: start, to: end) else { return }
            applyingEdit = true
            tv.replace(range, withText: edit.replacement)
            applyingEdit = false
            tv.selectedRange = edit.selection
            tv.scrollRangeToVisible(edit.selection)
            textDidChange()
        }

        private func textDidChange() {
            guard let tv = textView else { return }
            if parent.text != tv.text { parent.text = tv.text }
            tv.typingAttributes = CodeEditorTextView.plainAttributes
            highlight(force: false)
        }

        // MARK: Colors

        /// Colors the whole note a moment after typing stops (at once when `force`). Only attributes change, so the
        /// caret, selection, scroll position and Undo are left alone.
        func highlight(force: Bool) {
            highlightTask?.cancel()
            guard let tv = textView else { return }
            let dark = tv.traitCollection.userInterfaceStyle == .dark
            let length = (tv.text as NSString).length
            if !force, length > CodeEditorView.maxLiveHighlightLength { return }
            if length > CodeSyntaxHighlighter.maxHighlightedLength || CodeSyntaxHighlighter.highlightJSLanguage(for: parent.mime) == nil {
                lastDarkMode = dark
                return
            }
            highlightTask = Task { @MainActor [weak self] in
                if !force {
                    try? await Task.sleep(for: .milliseconds(350))
                    guard !Task.isCancelled else { return }
                }
                self?.applyHighlight(dark: dark)
            }
        }

        private func applyHighlight(dark: Bool) {
            guard let tv = textView, tv.markedTextRange == nil else { return }
            let code = tv.text ?? ""
            let colored = CodeSyntaxHighlighter.attributedString(code: code, mime: parent.mime, darkMode: dark)
            // Typing may have moved on while this ran; the next pause colors the new text.
            guard colored.string == code else { return }
            let storage = tv.textStorage
            let whole = NSRange(location: 0, length: storage.length)
            storage.beginEditing()
            storage.addAttributes(CodeEditorTextView.plainAttributes, range: whole)
            colored.enumerateAttribute(.foregroundColor, in: NSRange(location: 0, length: colored.length)) { value, range, _ in
                if let color = value as? UIColor, NSMaxRange(range) <= storage.length {
                    storage.addAttribute(.foregroundColor, value: color, range: range)
                }
            }
            storage.endEditing()
            lastDarkMode = dark
        }
    }
}

/// `UITextView` with Tab / Shift-Tab on a hardware keyboard for indenting.
final class CodeEditorTextView: UITextView {
    static let codeFont = UIFont.monospacedSystemFont(ofSize: 17, weight: .regular)
    static let plainAttributes: [NSAttributedString.Key: Any] = [.font: codeFont, .foregroundColor: UIColor.label]

    var onIndent: ((Bool) -> Void)?

    override var keyCommands: [UIKeyCommand]? {
        let tab = UIKeyCommand(input: "\t", modifierFlags: [], action: #selector(indentLines))
        tab.wantsPriorityOverSystemBehavior = true
        let shiftTab = UIKeyCommand(input: "\t", modifierFlags: .shift, action: #selector(outdentLines))
        shiftTab.wantsPriorityOverSystemBehavior = true
        return [tab, shiftTab] + (super.keyCommands ?? [])
    }

    @objc private func indentLines() { onIndent?(false) }
    @objc private func outdentLines() { onIndent?(true) }
}

/// The row above the keyboard: indent keys, the language's symbols and a key to put the keyboard away.
final class CodeKeyBar: UIInputView {
    enum Action {
        case insert(String)
        case indent
        case outdent
        case dismiss
    }

    private let onAction: (Action) -> Void

    init(keys: [String], onAction: @escaping (Action) -> Void) {
        self.onAction = onAction
        super.init(frame: CGRect(x: 0, y: 0, width: 0, height: 48), inputViewStyle: .keyboard)
        autoresizingMask = .flexibleWidth

        let stack = UIStackView()
        stack.axis = .horizontal
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false

        stack.addArrangedSubview(button(systemImage: "decrease.indent", label: String(localized: "Outdent", comment: "Code editor key: move lines one level left"), action: .outdent))
        stack.addArrangedSubview(button(systemImage: "increase.indent", label: String(localized: "Indent", comment: "Code editor key: move lines one level right"), action: .indent))
        for key in keys {
            stack.addArrangedSubview(button(title: key, action: .insert(key)))
        }

        let scroll = UIScrollView()
        scroll.showsHorizontalScrollIndicator = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)

        let done = button(systemImage: "keyboard.chevron.compact.down", label: String(localized: "Hide Keyboard", comment: "Code editor key: hide the keyboard"), action: .dismiss)
        done.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scroll)
        addSubview(done)

        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor, constant: 6),
            scroll.trailingAnchor.constraint(equalTo: done.leadingAnchor, constant: -6),
            scroll.topAnchor.constraint(equalTo: topAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            stack.centerYAnchor.constraint(equalTo: scroll.frameLayoutGuide.centerYAnchor),
            stack.heightAnchor.constraint(equalToConstant: 36),
            done.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor, constant: -6),
            done.centerYAnchor.constraint(equalTo: centerYAnchor),
            done.heightAnchor.constraint(equalToConstant: 36),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    private func button(title: String? = nil, systemImage: String? = nil, label: String? = nil, action: Action) -> UIButton {
        var config = UIButton.Configuration.gray()
        config.baseForegroundColor = .label
        config.cornerStyle = .medium
        config.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12)
        if let title {
            config.attributedTitle = AttributedString(title, attributes: AttributeContainer([.font: UIFont.monospacedSystemFont(ofSize: 18, weight: .medium)]))
        }
        if let systemImage {
            config.image = UIImage(systemName: systemImage)
        }
        let button = UIButton(configuration: config, primaryAction: UIAction { [weak self] _ in
            UIDevice.current.playInputClick()
            self?.onAction(action)
        })
        button.widthAnchor.constraint(greaterThanOrEqualToConstant: 40).isActive = true
        if let label { button.accessibilityLabel = label }
        return button
    }
}

extension CodeKeyBar: UIInputViewAudioFeedback {
    var enableInputClicksWhenVisible: Bool { true }
}
