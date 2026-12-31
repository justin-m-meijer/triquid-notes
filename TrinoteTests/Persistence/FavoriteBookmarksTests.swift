import SwiftData
import XCTest
@testable import Trinote

/// Favorites mirror Trilium's `#bookmarked` labels in the cache.
@MainActor
final class FavoriteBookmarksTests: XCTestCase {
    var persistence: PersistenceManager!
    var profileId = ""

    override func setUp() {
        super.setUp()
        let schema = Schema([
            ServerProfile.self, CachedNote.self, CachedBranch.self, CachedAttribute.self, RecentNote.self,
            OpenNoteTab.self, FavoriteNote.self, RecentSearch.self, DraftContent.self, PendingNoteCreation.self,
            PendingNoteBodyUpload.self, PendingBranchMove.self, PendingNoteDeletion.self, PendingAttachmentImport.self,
            SyncStatus.self, CachedImageData.self, CacheExcludedRootNote.self,
        ])
        let container = try! ModelContainer(for: schema, configurations: [ModelConfiguration(isStoredInMemoryOnly: true)])
        persistence = PersistenceManager(container: container)
        // The migration flag lives in UserDefaults; a fresh profile keeps tests independent.
        profileId = "bookmarks-test-" + UUID().uuidString
    }

    private func cacheNote(_ id: String, title: String) {
        persistence.context.insert(CachedNote(noteId: id, title: title, noteType: "text", mime: "text/html", serverProfileId: profileId))
    }

    private func bookmark(_ id: String) {
        persistence.context.insert(CachedAttribute(
            attributeId: "attr-\(id)", noteId: id, type: "label", name: "bookmarked", value: "", serverProfileId: profileId
        ))
    }

    func testBookmarkedNotesAppearAsFavorites() throws {
        cacheNote("n1", title: "Proxmox")
        bookmark("n1")
        try persistence.context.save()

        let favorites = try persistence.fetchFavorites(serverProfileId: profileId)
        XCTAssertEqual(favorites.map(\.noteId), ["n1"])
        XCTAssertEqual(favorites.first?.title, "Proxmox")
    }

    func testLocalFavoriteIsKeptUntilMigrated() throws {
        cacheNote("n1", title: "Local only")
        try persistence.addFavorite(noteId: "n1", title: "Local only", noteType: "text", serverProfileId: profileId)

        XCTAssertEqual(try persistence.fetchFavorites(serverProfileId: profileId).count, 1)

        persistence.markFavoritesMigratedToBookmarks(serverProfileId: profileId)
        XCTAssertTrue(try persistence.fetchFavorites(serverProfileId: profileId).isEmpty,
                      "after migration a favorite without #bookmarked was unbookmarked elsewhere")
    }

    func testConfirmedChangesUpdateCacheAndFavorites() throws {
        cacheNote("n1", title: "Proxmox")
        try persistence.context.save()
        persistence.markFavoritesMigratedToBookmarks(serverProfileId: profileId)
        let added = AttributeResponse(
            attributeId: "a1", noteId: "n1", type: "label", name: "bookmarked", value: "",
            position: 0, isInheritable: false, utcDateModified: nil
        )

        try persistence.applyBookmarkChange(added: added, removedAttributeIds: [], noteId: "n1", title: "Proxmox", noteType: "text", serverProfileId: profileId)
        XCTAssertEqual(try persistence.bookmarkedNoteIds(serverProfileId: profileId), ["n1"])
        XCTAssertEqual(try persistence.fetchFavorites(serverProfileId: profileId).map(\.noteId), ["n1"])

        try persistence.applyBookmarkChange(added: nil, removedAttributeIds: ["a1"], noteId: "n1", title: "Proxmox", noteType: "text", serverProfileId: profileId)
        XCTAssertTrue(try persistence.bookmarkedNoteIds(serverProfileId: profileId).isEmpty)
        XCTAssertTrue(try persistence.fetchFavorites(serverProfileId: profileId).isEmpty)
    }
}
