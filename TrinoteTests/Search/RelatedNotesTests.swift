import XCTest
import SwiftData
@testable import Trinote

final class RelatedNotesTests: XCTestCase {
    private var container: ModelContainer!

    override func setUp() async throws {
        container = try ModelContainer(
            for: Schema([CachedNote.self, CachedAttribute.self]),
            configurations: [ModelConfiguration(isStoredInMemoryOnly: true)]
        )
        let context = ModelContext(container)
        func note(_ id: String, _ title: String, _ body: String, protected: Bool = false) {
            context.insert(CachedNote(noteId: id, title: title, noteType: "text", mime: "text/html", isProtected: protected,
                                      content: Data("<p>\(body)</p>".utf8), serverProfileId: "p"))
        }
        note("tomato", "Tomaten zaaien", "Tomaten zaaien in maart, kas verwarmen, zaailingen verspenen in potten.")
        note("tomato2", "Kas onderhoud", "De kas schoonmaken voor de tomaten en zaailingen; ventilatie controleren.")
        note("proxmox", "Proxmox backup", "Backup schedule for the Proxmox cluster, ZFS snapshots and offsite replication.")
        note("zfs", "ZFS pool", "Scrub the ZFS pool monthly; snapshots are replicated offsite by the backup job.")
        note("secret", "Kas geheim", "tomaten zaailingen kas", protected: true)
        note("garden-label", "Random title", "Nothing in common at all here.")
        context.insert(CachedAttribute(attributeId: "a1", noteId: "garden-label", type: "label", name: "topic", value: "moestuin", serverProfileId: "p"))
        context.insert(CachedAttribute(attributeId: "a2", noteId: "tomato", type: "label", name: "topic", value: "moestuin", serverProfileId: "p"))
        try context.save()
    }

    func testFindsNotesAboutTheSameTopic() async throws {
        let index = RelatedNotesIndex(modelContainer: container)
        let tomato = try await index.related(to: "tomato", profileId: "p").map(\.noteId)
        XCTAssertEqual(tomato.first, "tomato2")
        XCTAssertFalse(tomato.contains("proxmox"))
        XCTAssertFalse(tomato.contains("secret"), "protected notes are never compared")

        let backup = try await index.related(to: "proxmox", profileId: "p").map(\.noteId)
        XCTAssertEqual(backup.first, "zfs")
    }

    func testSharedLabelLinksNotes() async throws {
        let related = try await RelatedNotesIndex(modelContainer: container).related(to: "garden-label", profileId: "p").map(\.noteId)
        XCTAssertEqual(related, ["tomato"])
    }

    func testUnknownNoteHasNoMatches() async throws {
        let related = try await RelatedNotesIndex(modelContainer: container).related(to: "missing", profileId: "p")
        XCTAssertTrue(related.isEmpty)
    }

    func testTermsFoldCaseAndAccentsAndDropStopWords() {
        XCTAssertEqual(RelatedNotesIndex.terms(in: "De Café opening van het Één-jarig bestaan 2026"), ["cafe", "opening", "een", "jarig", "bestaan"].filter { $0 != "een" })
    }
}
