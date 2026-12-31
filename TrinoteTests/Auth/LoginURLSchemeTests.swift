import XCTest
@testable import Trinote

@MainActor
final class LoginURLSchemeTests: XCTestCase {
    func testTypedHTTPWinsOverHTTPSPicker() {
        let viewModel = AuthViewModel()
        viewModel.urlScheme = .https
        viewModel.serverURL = "http://192.168.1.5:8080"
        XCTAssertEqual(viewModel.fullServerURL, "http://192.168.1.5:8080")
    }

    func testPickerAppliesWithoutTypedScheme() {
        let viewModel = AuthViewModel()
        viewModel.urlScheme = .http
        viewModel.serverURL = "notes.local:8080"
        XCTAssertEqual(viewModel.fullServerURL, "http://notes.local:8080")
    }

    func testAbsorbTypedSchemeMovesItIntoThePicker() {
        let viewModel = AuthViewModel()
        viewModel.urlScheme = .https
        viewModel.serverURL = "HTTP://127.0.0.1:37999"
        viewModel.absorbTypedScheme()
        XCTAssertEqual(viewModel.urlScheme, .http)
        XCTAssertEqual(viewModel.serverURL, "127.0.0.1:37999")
    }
}
