import XCTest
import SwiftData
@testable import Trinote

@MainActor
final class InboxNoteTests: XCTestCase {
    private var persistence: PersistenceManager!
    private let profileId = "server1"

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
    }

    private func cacheTopLevel(_ id: String, title: String) throws {
        try persistence.cacheNote(from: TestFixtures.noteResponse(id: id, title: title, parentNoteIds: ["root"]), serverProfileId: profileId)
        try persistence.cacheBranch(
            from: TestFixtures.branchResponse(branchId: "root_\(id)", noteId: id, parentNoteId: "root"),
            serverProfileId: profileId
        )
    }

    private func label(_ name: String, on noteId: String) throws {
        try persistence.cacheAttributeBatch(
            from: AttributeResponse(attributeId: "a_\(noteId)_\(name)", noteId: noteId, type: "label", name: name,
                                    value: "", position: 0, isInheritable: false, utcDateModified: nil),
            serverProfileId: profileId
        )
        try persistence.commitBatch()
    }

    func testNoInboxWithoutLabelOrName() throws {
        try cacheTopLevel("work", title: "Work")
        XCTAssertNil(InboxNote.find(profileId: profileId, persistence: persistence))
    }

    func testTopLevelNoteNamedLikeInboxIsTheInbox() throws {
        try cacheTopLevel("para", title: "00-Inbox")
        XCTAssertEqual(InboxNote.find(profileId: profileId, persistence: persistence)?.noteId, "para")
    }

    func testExactInboxTitleWinsOverAPrefixedOne() throws {
        try cacheTopLevel("para", title: "00-Inbox")
        try cacheTopLevel("plain", title: "Inbox")
        XCTAssertEqual(InboxNote.find(profileId: profileId, persistence: persistence)?.noteId, "plain")
    }

    func testTheInboxLabelWinsOverTheName() throws {
        try cacheTopLevel("para", title: "00-Inbox")
        try persistence.cacheNote(from: TestFixtures.noteResponse(id: "captures", title: "Captures", parentNoteIds: ["work"]), serverProfileId: profileId)
        try label("inbox", on: "captures")
        XCTAssertEqual(InboxNote.find(profileId: profileId, persistence: persistence)?.noteId, "captures")
    }

    func testAnInboxCreatedOfflineIsFoundStraightAway() throws {
        let created = try persistence.createOfflineChildNote(
            parentNoteId: "root", title: "Inbox", noteType: "text", mime: "text/html", initialContent: "",
            serverProfileId: profileId, initialAttributes: [NoteCreationAttribute(type: "label", name: "inbox", value: "")]
        )
        XCTAssertEqual(InboxNote.find(profileId: profileId, persistence: persistence)?.noteId, created.noteId)
    }
}
