import Security
import XCTest
@testable import Trinote

/// Uses a throwaway self-signed certificate (`Fixtures/test-client-certificate.*`, password
/// `trinote-test`). Each test works on its own host name and cleans up after itself.
final class ServerCertificatesTests: XCTestCase {
    private let host = "certs-\(UUID().uuidString.prefix(8).lowercased()).test"
    private static let fingerprint = "E7:D7:F6:89:51:72:E2:82:DE:58:63:33:42:34:F2:9B:83:7B:06:BD:FE:5B:17:25:3D:C8:70:73:B5:51:28:68"

    override func tearDown() {
        ServerCertificates.removeClientCertificate(forHost: host)
        ServerCertificates.removeTrust(forHost: host)
        super.tearDown()
    }

    private func fixture(_ ext: String) throws -> Data {
        let bundle = Bundle(for: Self.self)
        let url = try XCTUnwrap(bundle.url(forResource: "test-client-certificate", withExtension: ext, subdirectory: "Fixtures")
            ?? bundle.url(forResource: "test-client-certificate", withExtension: ext))
        return try Data(contentsOf: url)
    }

    private func certificate() throws -> SecCertificate {
        try XCTUnwrap(SecCertificateCreateWithData(nil, try fixture("der") as CFData))
    }

    func testFingerprintMatchesOpenSSL() throws {
        XCTAssertEqual(ServerCertificates.fingerprint(of: try certificate()), Self.fingerprint)
    }

    func testImportStoresAndRemovesClientCertificate() throws {
        XCTAssertNil(ServerCertificates.clientCertificate(forHost: host))
        let info = try ServerCertificates.importClientCertificate(p12: try fixture("p12"), password: "trinote-test", forHost: host)
        XCTAssertEqual(info.subject, "Trinote Test Client")
        XCTAssertNotNil(info.expires)
        XCTAssertEqual(ServerCertificates.clientCertificate(forHost: host.uppercased()), info, "hosts compare case-insensitively")

        ServerCertificates.removeClientCertificate(forHost: host)
        XCTAssertNil(ServerCertificates.clientCertificate(forHost: host))
    }

    func testWrongPasswordIsReported() throws {
        XCTAssertThrowsError(try ServerCertificates.importClientCertificate(p12: try fixture("p12"), password: "nope", forHost: host)) { error in
            XCTAssertEqual(error as? ServerCertificates.ImportError, .wrongPassword)
        }
        XCTAssertThrowsError(try ServerCertificates.importClientCertificate(p12: Data("junk".utf8), password: "x", forHost: host))
    }

    func testClientCertificateChallengeUsesStoredIdentity() throws {
        let challenge = Self.challenge(host: host, method: NSURLAuthenticationMethodClientCertificate)
        XCTAssertEqual(ServerCertificates.handle(challenge).0, .performDefaultHandling)

        try ServerCertificates.importClientCertificate(p12: try fixture("p12"), password: "trinote-test", forHost: host)
        let (disposition, credential) = ServerCertificates.handle(challenge)
        XCTAssertEqual(disposition, .useCredential)
        XCTAssertNotNil(credential?.identity)
    }

    /// A self-signed certificate fails system evaluation; only its exact pinned fingerprint is accepted.
    func testSelfSignedServerNeedsMatchingPin() throws {
        var trust: SecTrust?
        SecTrustCreateWithCertificates(try certificate(), SecPolicyCreateSSL(true, host as CFString), &trust)
        let challenge = Self.challenge(host: host, method: NSURLAuthenticationMethodServerTrust, trust: try XCTUnwrap(trust))

        XCTAssertEqual(ServerCertificates.handle(challenge).0, .performDefaultHandling, "unknown certificates are left to the system (which rejects them)")

        try ServerCertificates.trust(fingerprint: String(repeating: "AA:", count: 31) + "AA", forHost: host)
        XCTAssertEqual(ServerCertificates.handle(challenge).0, .performDefaultHandling, "a different pin does not match")

        try ServerCertificates.trust(fingerprint: Self.fingerprint, forHost: host)
        let (disposition, credential) = ServerCertificates.handle(challenge)
        XCTAssertEqual(disposition, .useCredential)
        XCTAssertNotNil(credential)

        ServerCertificates.removeTrust(forHost: host)
        XCTAssertEqual(ServerCertificates.handle(challenge).0, .performDefaultHandling)
    }

    // MARK: - Helpers

    private final class ProtectionSpace: URLProtectionSpace, @unchecked Sendable {
        let trust: SecTrust?
        init(host: String, method: String, trust: SecTrust?) {
            self.trust = trust
            super.init(host: host, port: 443, protocol: "https", realm: nil, authenticationMethod: method)
        }
        required init?(coder: NSCoder) { nil }
        override var serverTrust: SecTrust? { trust }
    }

    private final class Sender: NSObject, URLAuthenticationChallengeSender {
        func use(_ credential: URLCredential, for challenge: URLAuthenticationChallenge) {}
        func continueWithoutCredential(for challenge: URLAuthenticationChallenge) {}
        func cancel(_ challenge: URLAuthenticationChallenge) {}
    }

    private static func challenge(host: String, method: String, trust: SecTrust? = nil) -> URLAuthenticationChallenge {
        URLAuthenticationChallenge(
            protectionSpace: ProtectionSpace(host: host, method: method, trust: trust),
            proposedCredential: nil,
            previousFailureCount: 0,
            failureResponse: nil,
            error: nil,
            sender: Sender()
        )
    }
}
