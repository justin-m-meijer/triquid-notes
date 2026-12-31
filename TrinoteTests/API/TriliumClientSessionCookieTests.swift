import Foundation
import XCTest
@testable import Trinote

/// The login cookie a relaunch restores from: only the session the server accepted is handed out for saving, and a
/// signed-out client doesn't ask `/bootstrap` for a CSRF token (that opens an anonymous session whose cookie used to
/// replace the login in the Keychain).
final class TriliumClientSessionCookieTests: XCTestCase {

    final class RecordingURLProtocol: URLProtocol {
        nonisolated(unsafe) static var requestedPaths: [String] = []
        nonisolated(unsafe) static var status = 200

        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

        override func startLoading() {
            let path = request.url?.path ?? ""
            Self.requestedPaths.append(path)
            let body = path.hasSuffix("/api/app-info") ? #"{"appVersion":"0.106.0","dbVersion":240}"# : "{}"
            let response = HTTPURLResponse(url: request.url!, statusCode: Self.status, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        }

        override func stopLoading() {}
    }

    private let baseURL = URL(string: "https://session-cookie.test")!

    override func setUp() {
        super.setUp()
        RecordingURLProtocol.requestedPaths = []
        RecordingURLProtocol.status = 200
    }

    override func tearDown() {
        for cookie in HTTPCookieStorage.shared.cookies(for: baseURL) ?? [] {
            HTTPCookieStorage.shared.deleteCookie(cookie)
        }
        super.tearDown()
    }

    private func cookie(_ name: String, _ value: String) -> HTTPCookie {
        HTTPCookie(properties: [.domain: "session-cookie.test", .path: "/", .name: name, .value: value])!
    }

    private func makeClient(sessionId: String?) -> TriliumClient {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [RecordingURLProtocol.self]
        var cookies = [cookie("trilium-csrf", "csrf-token|hash")]
        if let sessionId { cookies.append(cookie("trilium.sid", sessionId)) }
        return TriliumClient(
            baseURL: baseURL,
            persistedCookieData: TriliumCookieArchive.export(cookies: cookies, for: baseURL),
            urlSessionConfiguration: config
        )
    }

    func testNothingIsHandedOutBeforeTheServerConfirmedTheSession() async {
        let client = makeClient(sessionId: "signed-in")
        let data = await client.exportVerifiedSessionCookieData()
        XCTAssertNil(data)
    }

    func testTheConfirmedSessionIsHandedOut() async throws {
        let client = makeClient(sessionId: "signed-in")
        try await client.restoreSession()
        let data = await client.exportVerifiedSessionCookieData()
        XCTAssertNotNil(data)
    }

    func testARefusedSessionIsNotHandedOut() async {
        RecordingURLProtocol.status = 401
        let client = makeClient(sessionId: "expired")
        try? await client.restoreSession()
        let data = await client.exportVerifiedSessionCookieData()
        XCTAssertNil(data)
    }

    func testAnotherSessionInTheJarIsNotHandedOut() async throws {
        let client = makeClient(sessionId: "signed-in")
        try await client.restoreSession()
        HTTPCookieStorage.shared.setCookie(cookie("trilium.sid", "anonymous"))
        let data = await client.exportVerifiedSessionCookieData()
        XCTAssertNil(data)
    }

    func testEndingAProtectedSessionWithoutALoginAsksNothingOfTheServer() async throws {
        let client = makeClient(sessionId: nil)
        try await client.exitProtectedSession()
        XCTAssertEqual(RecordingURLProtocol.requestedPaths, [])
    }
}
