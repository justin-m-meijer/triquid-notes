import XCTest
import UIKit
@testable import Trinote

final class NoteListThumbnailTests: XCTestCase {
    private func picture(width: Int, height: Int) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    func testALargePictureBecomesSmallAndKeepsItsShape() throws {
        let full = try XCTUnwrap(picture(width: 4032, height: 3024).jpegData(compressionQuality: 0.9))
        let small = try XCTUnwrap(NoteListLoader.listThumbnail(of: full))
        let image = try XCTUnwrap(UIImage(data: small))
        XCTAssertEqual(image.size.width, 480)
        XCTAssertEqual(image.size.height, 360)
    }

    func testASmallPictureIsNotEnlarged() throws {
        let full = try XCTUnwrap(picture(width: 100, height: 80).pngData())
        let image = try XCTUnwrap(NoteListLoader.listThumbnail(of: full).flatMap(UIImage.init(data:)))
        XCTAssertLessThanOrEqual(image.size.width, 100)
    }

    func testDataThatIsNoPictureGivesNoThumbnail() {
        XCTAssertNil(NoteListLoader.listThumbnail(of: Data("<svg></svg>".utf8)))
    }
}
