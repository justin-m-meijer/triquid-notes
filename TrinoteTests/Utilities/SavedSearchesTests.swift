import XCTest
@testable import Trinote

@MainActor
final class SavedSearchesTests: XCTestCase {
    private var saved: Any?
    private let server = ServerProfile(name: "Home", baseURL: "https://notes.example.com")
    private let other = ServerProfile(name: "Work", baseURL: "https://work.example.com")

    override func setUp() {
        super.setUp()
        saved = UserDefaults.standard.object(forKey: SavedSearches.storageKey)
        UserDefaults.standard.removeObject(forKey: SavedSearches.storageKey)
    }

    override func tearDown() {
        UserDefaults.standard.set(saved, forKey: SavedSearches.storageKey)
        super.tearDown()
    }

    func testSavedSearchesBelongToTheirServer() {
        SavedSearches.add(name: "Recipes", query: "#recipe", profile: server)
        XCTAssertEqual(SavedSearches.list(for: server).map(\.name), ["Recipes"])
        XCTAssertTrue(SavedSearches.list(for: other).isEmpty)
    }

    func testSavingTheSameQueryAgainReplacesIt() {
        SavedSearches.add(name: "Recipes", query: "#recipe", profile: server)
        SavedSearches.add(name: "Cooking", query: " #recipe ", profile: server)
        XCTAssertEqual(SavedSearches.list(for: server).map(\.name), ["Cooking"])
        XCTAssertTrue(SavedSearches.contains(query: "#recipe", profile: server))
    }

    func testAnEmptyNameFallsBackToTheQuery() {
        SavedSearches.add(name: "  ", query: "trip", profile: server)
        XCTAssertEqual(SavedSearches.list(for: server).first?.name, "trip")
    }

    func testRenameAndRemove() {
        SavedSearches.add(name: "Trips", query: "trip", profile: server)
        let search = SavedSearches.list(for: server)[0]
        SavedSearches.rename(search, to: "Holidays", profile: server)
        XCTAssertEqual(SavedSearches.list(for: server).first?.name, "Holidays")
        SavedSearches.remove(query: "trip", profile: server)
        XCTAssertTrue(SavedSearches.list(for: server).isEmpty)
    }
}
