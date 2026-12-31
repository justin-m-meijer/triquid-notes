import XCTest
@testable import Trinote

@MainActor
final class ShareImportCoordinatorTests: XCTestCase {
    private let shareURL = SharedImportConstants.hostOpenURL
    private var appState: AppState!
    private var coordinator: ShareImportCoordinator!

    override func setUp() async throws {
        try await super.setUp()
        SharedImportStore.clear()
        appState = AppState()
        appState.activeProfile = ServerProfile(name: "Test", baseURL: "http://127.0.0.1:1")
        coordinator = ShareImportCoordinator()
        coordinator.configure(appState: appState)
    }

    override func tearDown() async throws {
        SharedImportStore.clear()
        try await super.tearDown()
    }

    private func stagePDF() throws {
        let payload = SharedImportPayload(
            filename: "ticket.pdf",
            mimeType: "application/pdf",
            uti: "com.adobe.pdf",
            kind: .file,
            text: nil,
            hasBinaryData: true
        )
        try SharedImportStore.write(payload: payload, binaryData: Data("%PDF-1.4".utf8))
    }

    /// The app opened by the share sheet: the session comes back only after the file is read. An
    /// explanation alert here can't show over Quick capture, and failing to show cancels the import.
    func testFileSharedBeforeSignInCompletesOpensQuickCaptureOnly() throws {
        appState.isLoading = true
        try stagePDF()
        coordinator.handleOpenURL(shareURL)
        XCTAssertEqual(coordinator.phase, .idle, "No sign-in alert while the session is still being restored")
        XCTAssertNil(coordinator.quickCaptureFile)

        appState.isLoading = false
        appState.isAuthenticated = true
        coordinator.onAuthenticated()

        XCTAssertEqual(coordinator.phase, .idle)
        XCTAssertEqual(coordinator.quickCaptureFile?.payload.filename, "ticket.pdf")
        XCTAssertTrue(SharedImportStore.peekExists())
    }

    func testFileSharedWhenSignedOutAsksToSignInAndKeepsTheFile() throws {
        appState.isLoading = false
        try stagePDF()
        coordinator.handleOpenURL(shareURL)
        XCTAssertEqual(coordinator.phase, .needsSignIn)

        appState.isAuthenticated = true
        coordinator.onAuthenticated()

        XCTAssertEqual(coordinator.phase, .idle)
        XCTAssertEqual(coordinator.quickCaptureFile?.payload.filename, "ticket.pdf")
    }

    func testTextSharedBeforeSignInCompletesStillExplains() throws {
        let payload = SharedImportPayload(
            filename: nil,
            mimeType: "text/plain",
            uti: "public.plain-text",
            kind: .plainText,
            text: "Hello",
            hasBinaryData: false
        )
        try SharedImportStore.write(payload: payload, binaryData: nil)
        coordinator.handleOpenURL(shareURL)

        appState.isAuthenticated = true
        coordinator.onAuthenticated()

        XCTAssertEqual(coordinator.phase, .showExplanation)
        XCTAssertNil(coordinator.quickCaptureFile)
    }

    func testDiscardedFileIsNotOfferedAgainOnTheNextSignIn() throws {
        appState.isAuthenticated = true
        try stagePDF()
        coordinator.handleOpenURL(shareURL)
        XCTAssertNotNil(coordinator.quickCaptureFile)

        coordinator.discardQuickCaptureFile()
        coordinator.onAuthenticated()

        XCTAssertEqual(coordinator.phase, .idle)
        XCTAssertNil(coordinator.quickCaptureFile)
        XCTAssertNil(coordinator.pendingPackage)
    }
}

final class SharedSafariPageTests: XCTestCase {
    private let pdf = Data("%PDF-1.7 test".utf8)

    func testArticleIsAClip() throws {
        let page = SharedSafariPage(preprocessingResults: [
            "url": "https://example.com/a", "title": "A", "articleHtml": "<p>Text</p>", "selectionHtml": "",
        ])
        guard case .article(let clip) = page else { return XCTFail("Expected an article, got \(String(describing: page))") }
        XCTAssertEqual(clip.html, "<p>Text</p>")
    }

    /// What Safari really returned for a PDF: the address and an empty article.
    func testPDFPageWithFetchedBytesKeepsThem() {
        let page = SharedSafariPage(preprocessingResults: [
            "url": "https://example.com/report.pdf", "articleHtml": "", "selectionHtml": "",
            "pdfBase64": pdf.base64EncodedString(),
        ])
        XCTAssertEqual(page, .noArticle(url: URL(string: "https://example.com/report.pdf")!, pdfData: pdf))
    }

    func testPDFPageWithoutBytesLeavesTheDownloadToTheExtension() {
        let page = SharedSafariPage(preprocessingResults: ["url": "https://example.com/report.pdf", "articleHtml": ""])
        XCTAssertEqual(page, .noArticle(url: URL(string: "https://example.com/report.pdf")!, pdfData: nil))
    }

    func testBytesThatAreNotAPDFAreDropped() {
        let page = SharedSafariPage(preprocessingResults: [
            "url": "https://example.com/report.pdf", "articleHtml": "",
            "pdfBase64": Data("<html>Log in</html>".utf8).base64EncodedString(),
        ])
        XCTAssertEqual(page, .noArticle(url: URL(string: "https://example.com/report.pdf")!, pdfData: nil))
    }

    func testResultWithoutAddressIsNothing() {
        XCTAssertNil(SharedSafariPage(preprocessingResults: ["articleHtml": ""]))
    }

    func testPDFFilenames() {
        XCTAssertEqual(SharedSafariPage.pdfFilename(for: URL(string: "https://e.com/a/Report%202026.pdf?x=1")!), "Report 2026.pdf")
        XCTAssertEqual(SharedSafariPage.pdfFilename(for: URL(string: "https://e.com/REPORT.PDF")!), "REPORT.PDF")
        XCTAssertEqual(SharedSafariPage.pdfFilename(for: URL(string: "https://e.com/download")!), "download.pdf")
        XCTAssertEqual(SharedSafariPage.pdfFilename(for: URL(string: "https://e.com/")!), "document.pdf")
    }
}
