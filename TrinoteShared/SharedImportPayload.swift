import Foundation

/// Metadata written by the Share Extension for the main app to consume.
struct SharedImportPayload: Codable, Sendable, Equatable {
    var id: String
    var createdAt: Date
    var filename: String?
    var mimeType: String?
    var uti: String?
    var kind: SharedImportKind
    /// UTF-8 text when kind is `.plainText` or `.markdown`, or a shared URL string.
    var text: String?
    /// When true, binary bytes live at `SharedImportConstants.binaryFileName` in the App Group.
    var hasBinaryData: Bool
    /// Plain text for the note body next to a `.file` attachment (the recognized text of a scan).
    var bodyText: String?
    /// The clipped page when kind is `.webClip`.
    var webClip: SharedWebClip?

    init(
        id: String = UUID().uuidString,
        createdAt: Date = .now,
        filename: String?,
        mimeType: String?,
        uti: String?,
        kind: SharedImportKind,
        text: String?,
        hasBinaryData: Bool,
        bodyText: String? = nil,
        webClip: SharedWebClip? = nil
    ) {
        self.id = id
        self.createdAt = createdAt
        self.filename = filename
        self.mimeType = mimeType
        self.uti = uti
        self.kind = kind
        self.text = text
        self.hasBinaryData = hasBinaryData
        self.bodyText = bodyText
        self.webClip = webClip
    }
}

/// What TriClipper.js extracted from a page.
struct SharedWebClip: Codable, Sendable, Equatable {
    var url: String
    var title: String
    var site: String
    var author: String
    var published: String
    var excerpt: String
    /// The article, or the selection when there was one, in Trilium's HTML subset.
    var html: String
    var isSelection: Bool

    /// From the dictionary TriClipper.js returns (`TriClipperExtract()`).
    init?(dictionary: [String: Any]) {
        guard let url = dictionary["url"] as? String, !url.isEmpty else { return nil }
        let selection = (dictionary["selectionHtml"] as? String) ?? ""
        let article = (dictionary["articleHtml"] as? String) ?? ""
        self.url = url
        self.title = (dictionary["title"] as? String) ?? ""
        self.site = (dictionary["site"] as? String) ?? ""
        self.author = (dictionary["author"] as? String) ?? ""
        self.published = (dictionary["published"] as? String) ?? ""
        self.excerpt = (dictionary["excerpt"] as? String) ?? ""
        self.isSelection = !selection.isEmpty
        self.html = selection.isEmpty ? article : selection
    }
}

/// What Safari handed over for the shared page. With a preprocessing file, that is only what
/// TriClipper.js returned: no file and no URL item, also when the page is a PDF.
enum SharedSafariPage: Sendable, Equatable {
    case article(SharedWebClip)
    /// Nothing to clip, as on a PDF. `pdfData` is the file when TriClipper.js could fetch it.
    case noArticle(url: URL, pdfData: Data?)

    init?(preprocessingResults results: [String: Any]) {
        guard let clip = SharedWebClip(dictionary: results) else { return nil }
        if !clip.html.isEmpty {
            self = .article(clip)
            return
        }
        guard let url = URL(string: clip.url) else { return nil }
        let pdfData = (results["pdfBase64"] as? String).flatMap { Data(base64Encoded: $0) }
        self = .noArticle(url: url, pdfData: pdfData.flatMap { Self.isPDF($0) ? $0 : nil })
    }

    static func isPDF(_ data: Data) -> Bool {
        data.starts(with: Data("%PDF-".utf8))
    }

    /// The name from the address, which doesn't always end in .pdf (`/download?id=3`).
    static func pdfFilename(for url: URL) -> String {
        let name = url.lastPathComponent
        if name.isEmpty || name == "/" { return "document.pdf" }
        return name.lowercased().hasSuffix(".pdf") ? name : name + ".pdf"
    }
}

/// Payload plus optional binary bytes loaded from the App Group.
struct SharedImportPackage: Sendable, Equatable {
    var payload: SharedImportPayload
    var binaryData: Data?
}
