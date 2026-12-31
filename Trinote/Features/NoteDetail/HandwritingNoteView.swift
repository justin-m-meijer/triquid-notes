import SwiftUI
import UIKit
import WebKit

/// Trilium 0.108 handwriting notes: `code` notes of `application/vnd.triliumnotes.handwriting+json`.
enum HandwritingNote {
    static let mime = NoteIconClassResolver.handwritingMime
    /// The picture Trilium shows where the note is embedded as an image, and in previews.
    static let exportAttachmentTitle = "handwriting-export.svg"

    static func isHandwriting(type: NoteType, mime: String) -> Bool {
        type == .code && mime == Self.mime
    }

    /// A document the page wrote: an object whose `objects` is a list. `""` (page not loaded) or anything else
    /// would erase the note.
    static func isUsableDocument(_ json: String) -> Bool {
        guard let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        return object["objects"] is [Any]
    }

    /// The labels of the page's toolbar and notices, in the app's language.
    static var pageLabels: [String: String] {
        [
            "pen": String(localized: "Pen", comment: "Handwriting toolbar: pen tool"),
            "highlighter": String(localized: "Highlighter", comment: "Handwriting toolbar: highlighter tool"),
            "eraser": String(localized: "Eraser", comment: "Handwriting toolbar: eraser tool"),
            "autoColor": String(localized: "Text color", comment: "Handwriting toolbar: ink in the theme's text color"),
            "thin": String(localized: "Thin", comment: "Handwriting toolbar: stroke width"),
            "medium": String(localized: "Medium", comment: "Handwriting toolbar: stroke width"),
            "thick": String(localized: "Thick", comment: "Handwriting toolbar: stroke width"),
            "undo": String(localized: "Undo", comment: "Handwriting toolbar"),
            "redo": String(localized: "Redo", comment: "Handwriting toolbar"),
            "fingerDraws": String(localized: "Draw with finger", comment: "Handwriting toolbar: let a finger draw instead of scroll"),
            "fitWidth": String(localized: "Fit width", comment: "Handwriting toolbar: zoom so the page fills the width"),
            "pdfPage": String(localized: "PDF page", comment: "Handwriting note: placeholder on a sheet that holds a PDF page; a number follows"),
            "noteBox": String(localized: "Note", comment: "Handwriting note: label of a box that shows another note"),
            "tooNew": String(localized: "This note was saved by a newer version of Trilium and can only be viewed here.", comment: "Handwriting note: notice for a document format newer than the app knows"),
        ]
    }
}

/// Main actor: it only forwards to the web view coordinator.
@MainActor
final class HandwritingEditorBridge: ObservableObject {
    fileprivate weak var coordinator: HandwritingWebView.Coordinator?

    /// The document and its preview picture; `json` is `""` while the page has not loaded.
    func getDocument(completion: @escaping (_ json: String, _ svg: String, _ changed: Bool) -> Void) {
        guard let coordinator else {
            completion("", "", false)
            return
        }
        coordinator.getDocument(completion: completion)
    }
}

/// Shows a handwriting note; with `bridge`, Apple Pencil (or a finger, when asked) adds and erases strokes.
struct HandwritingNoteView: View {
    let json: String
    var bridge: HandwritingEditorBridge?
    var onChanged: (() -> Void)?
    var imageBytes: TriliumImageSchemeHandler.ByteProvider?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HandwritingWebView(
            json: json,
            readOnly: bridge == nil,
            dark: colorScheme == .dark,
            bridge: bridge,
            onChanged: onChanged,
            imageBytes: imageBytes
        )
        .background {
            if bridge != nil {
                NavigationPopGestureBlocker(blocked: true, label: "HandwritingEditor")
            }
        }
    }
}

private struct HandwritingWebView: UIViewRepresentable {
    let json: String
    let readOnly: Bool
    let dark: Bool
    let bridge: HandwritingEditorBridge?
    var onChanged: (() -> Void)?
    var imageBytes: TriliumImageSchemeHandler.ByteProvider?

    private static let messageNames = ["handwritingPageReady", "handwritingReady", "handwritingChanged", "handwritingTool"]

    func makeCoordinator() -> Coordinator {
        Coordinator(json: json, readOnly: readOnly, dark: dark, onChanged: onChanged)
    }

    func makeUIView(context: Context) -> WKWebView {
        let coordinator = context.coordinator
        bridge?.coordinator = coordinator

        let controller = WKUserContentController()
        for name in Self.messageNames { controller.add(coordinator, name: name) }
        let config = WKWebViewConfiguration()
        config.userContentController = controller
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        if let imageBytes {
            let handler = TriliumImageSchemeHandler(provider: imageBytes)
            config.setURLSchemeHandler(handler, forURLScheme: TriliumImageScheme.scheme)
            coordinator.imageSchemeHandler = handler
        }

        let webView = PopGestureSuppressingWKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = coordinator
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        // The page scrolls itself; the outer scroll view must not take the pencil's drags.
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.bounces = false
        webView.allowsBackForwardNavigationGestures = false
        if #available(iOS 16.4, *) {
            webView.isInspectable = true
        }
        coordinator.webView = webView
        webView.applyTrinoteAppearanceMode()

        if !readOnly {
            // Apple Pencil double tap / squeeze: the eraser and back.
            let pencil = UIPencilInteraction()
            pencil.delegate = coordinator
            webView.addInteraction(pencil)
        }

        if let url = Bundle.main.url(forResource: "handwriting-editor", withExtension: "html") {
            webView.loadFileURL(url, allowingReadAccessTo: Bundle.main.bundleURL)
        }
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        webView.applyTrinoteAppearanceMode()
        context.coordinator.onChanged = onChanged
        context.coordinator.setDark(dark)
        // A read-only view follows the note's content (a sync or a save elsewhere).
        if readOnly { context.coordinator.reloadIfChanged(json) }
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        let controller = webView.configuration.userContentController
        for name in messageNames { controller.removeScriptMessageHandler(forName: name) }
        (webView as? PopGestureSuppressingWKWebView)?.restoreNavigationPopGesture()
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler, UIPencilInteractionDelegate {
        weak var webView: WKWebView?
        var onChanged: (() -> Void)?
        var imageSchemeHandler: TriliumImageSchemeHandler?
        private var json: String
        private let readOnly: Bool
        private var dark: Bool
        private var pageReady = false
        private var documentReady = false

        init(json: String, readOnly: Bool, dark: Bool, onChanged: (() -> Void)?) {
            self.json = json
            self.readOnly = readOnly
            self.dark = dark
            self.onChanged = onChanged
        }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            switch message.name {
            case "handwritingPageReady":
                pageReady = true
                loadDocument()
            case "handwritingReady":
                documentReady = true
            case "handwritingChanged":
                DispatchQueue.main.async { [weak self] in self?.onChanged?() }
            default:
                break
            }
        }

        private func loadDocument() {
            guard pageReady, let webView else { return }
            documentReady = false
            webView.callAsyncJavaScript(
                "window.handwriting.load(json, { readOnly: readOnly, dark: dark, labels: labels });",
                arguments: ["json": json, "readOnly": readOnly, "dark": dark, "labels": HandwritingNote.pageLabels],
                in: nil,
                in: .page
            ) { result in
                if case .failure(let error) = result { Log.ui.error("Handwriting load failed: \(error.localizedDescription)") }
            }
        }

        func reloadIfChanged(_ newJSON: String) {
            guard newJSON != json else { return }
            json = newJSON
            loadDocument()
        }

        func setDark(_ newDark: Bool) {
            guard newDark != dark else { return }
            dark = newDark
            webView?.evaluateJavaScript("window.handwriting && window.handwriting.setDark(\(newDark));")
        }

        func getDocument(completion: @escaping (_ json: String, _ svg: String, _ changed: Bool) -> Void) {
            guard documentReady, let webView else {
                completion("", "", false)
                return
            }
            webView.callAsyncJavaScript(
                "return [window.handwriting.getData(), window.handwriting.isChanged() ? window.handwriting.exportSVG() : '', window.handwriting.isChanged()];",
                arguments: [:],
                in: nil,
                in: .page
            ) { result in
                switch result {
                case .success(let value):
                    let parts = value as? [Any] ?? []
                    completion(parts.first as? String ?? "", parts.dropFirst().first as? String ?? "", parts.last as? Bool ?? false)
                case .failure(let error):
                    Log.ui.error("Handwriting getData failed: \(error.localizedDescription)")
                    completion("", "", false)
                }
            }
        }

        // MARK: Apple Pencil

        func pencilInteractionDidTap(_ interaction: UIPencilInteraction) {
            webView?.evaluateJavaScript("window.handwriting && window.handwriting.toggleEraser();")
        }

        @available(iOS 17.5, *)
        func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveTap tap: UIPencilInteraction.Tap) {
            webView?.evaluateJavaScript("window.handwriting && window.handwriting.toggleEraser();")
        }

        // MARK: Navigation

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            pageReady = false
            documentReady = false
            if let url = Bundle.main.url(forResource: "handwriting-editor", withExtension: "html") {
                webView.loadFileURL(url, allowingReadAccessTo: Bundle.main.bundleURL)
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
            // Only the page itself loads here; links in text boxes open nowhere.
            navigationAction.navigationType == .other ? .allow : .cancel
        }
    }
}

/// A handwriting note in the read-only note body: as tall as the note's viewport, scrolling inside.
struct HandwritingReadOnlyBody: View {
    let json: String
    var imageBytes: TriliumImageSchemeHandler.ByteProvider?
    @State private var viewportHeight: CGFloat = 0

    var body: some View {
        HandwritingNoteView(json: json, imageBytes: imageBytes)
            .frame(height: max(420, viewportHeight - 24))
            .background {
                EnclosingScrollViewportHeightReader { height in
                    if abs(height - viewportHeight) > 0.5 { viewportHeight = height }
                }
            }
    }
}
