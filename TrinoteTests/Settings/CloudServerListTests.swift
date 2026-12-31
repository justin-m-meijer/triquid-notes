import XCTest
@testable import Trinote

@MainActor
final class CloudServerListTests: XCTestCase {
    private typealias Server = SettingsCloudSync.CloudServer

    private func server(_ url: String, _ devices: [String]? = nil) -> Server {
        Server(name: url, url: url, auth: "password", devices: devices)
    }

    func testRemovingOnOneDeviceKeepsTheServerForTheOther() {
        let shared = [server("https://notes.example", ["phone", "ipad"])]
        let afterIPadRemoves = SettingsCloudSync.merged(shared, mine: [], device: "ipad")
        XCTAssertEqual(afterIPadRemoves.map(\.id), ["https://notes.example"])
        XCTAssertEqual(afterIPadRemoves.first?.devices, ["phone"])
    }

    func testTheLastDeviceRemovingDropsTheServer() {
        let shared = [server("https://notes.example", ["ipad"])]
        XCTAssertTrue(SettingsCloudSync.merged(shared, mine: [], device: "ipad").isEmpty)
    }

    func testSigningInAddsThisDevice() {
        let shared = [server("https://notes.example", ["phone"])]
        let merged = SettingsCloudSync.merged(shared, mine: [server("https://notes.example")], device: "ipad")
        XCTAssertEqual(merged.first?.devices, ["phone", "ipad"])
    }

    func testEntriesFromOlderBuildsStayListed() {
        let shared = [server("https://old.example")]
        XCTAssertEqual(SettingsCloudSync.merged(shared, mine: [], device: "ipad").map(\.id), ["https://old.example"])
    }
}
