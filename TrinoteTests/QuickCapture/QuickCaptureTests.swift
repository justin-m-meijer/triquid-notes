import PDFKit
import XCTest
@testable import Trinote

final class QuickCaptureTests: XCTestCase {

    private func page(text: String) -> UIImage {
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 1200, height: 400), format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 1200, height: 400))
            (text as NSString).draw(
                at: CGPoint(x: 60, y: 140),
                withAttributes: [.font: UIFont.systemFont(ofSize: 96, weight: .semibold), .foregroundColor: UIColor.black]
            )
        }
    }

    func testPDFHasOnePagePerScannedPage() throws {
        let data = QuickCapture.pdfData(from: [page(text: "One"), page(text: "Two")])
        let document = try XCTUnwrap(PDFDocument(data: data))
        XCTAssertEqual(document.pageCount, 2)
    }

    func testRecognizesTextOnEachPage() async {
        let text = await QuickCapture.recognizedText(in: [page(text: "Hello Trinote"), page(text: "Second page")])
        XCTAssertTrue(text.localizedCaseInsensitiveContains("Trinote"), text)
        XCTAssertTrue(text.localizedCaseInsensitiveContains("Second"), text)
        XCTAssertTrue(text.contains("\n\n"), "pages are separated by a blank line")
    }

    /// "kerst=kerst" (the label model repeating the name as the value) reads as the tag.
    func testLabelValueRepeatingTheNameReadsAsTheTag() {
        XCTAssertEqual(NoteLabelVisibility.friendlyText(name: "kerst", value: "kerst"), "kerst")
        XCTAssertEqual(NoteLabelVisibility.friendlyText(name: "Vakantie", value: "vakantie"), "Vakantie")
        XCTAssertEqual(NoteLabelVisibility.friendlyText(name: "status", value: "todo"), "status: todo")
        XCTAssertEqual(NoteLabelVisibility.friendlyText(raw: "kerst=kerst"), "kerst")
    }

    /// A PDF's text layer is read for summaries and label suggestions.
    @MainActor
    func testPDFTextLayerIsRead() async {
        let pdf = """
        %PDF-1.4
        1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj
        2 0 obj<</Type/Pages/Kids[3 0 R]/Count 1>>endobj
        3 0 obj<</Type/Page/Parent 2 0 R/MediaBox[0 0 400 200]/Contents 4 0 R/Resources<</Font<</F1 5 0 R>>>>>>endobj
        4 0 obj<</Length 60>>stream
        BT /F1 18 Tf 20 100 Td (Kerstmarkt Gemeentegrot ticket) Tj ET
        endstream endobj
        5 0 obj<</Type/Font/Subtype/Type1/BaseFont/Helvetica>>endobj
        trailer<</Root 1 0 R>>
        %%EOF
        """
        let text = await NoteVisualText.pdfText(Data(pdf.utf8))
        XCTAssertTrue(text.contains("Kerstmarkt"), text)
    }
}
