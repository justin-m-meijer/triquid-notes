import XCTest
@testable import Trinote

/// Runs the app's real `TriliumClient` against a live Trilium server. Skipped unless the test run gets
/// `TRINOTE_LIVE_URL` and `TRINOTE_LIVE_PASSWORD_FILE` (pass them to `xcodebuild` as `TEST_RUNNER_TRINOTE_LIVE_URL`
/// and `TEST_RUNNER_TRINOTE_LIVE_PASSWORD_FILE`). Every test works under a fresh parent note and deletes it after.
///
/// Use a throwaway server: the tests create, change, move and delete notes.
final class LiveTriliumServerTests: XCTestCase {

    private var client: TriliumClient!
    private var sandboxNoteId: String?

    override func setUp() async throws {
        try await super.setUp()
        let env = ProcessInfo.processInfo.environment
        guard let urlString = env["TRINOTE_LIVE_URL"], let url = URL(string: urlString),
              let passwordFile = env["TRINOTE_LIVE_PASSWORD_FILE"],
              let password = try? String(contentsOfFile: passwordFile, encoding: .utf8)
                .trimmingCharacters(in: .whitespacesAndNewlines),
              !password.isEmpty
        else {
            throw XCTSkip("No live Trilium server configured")
        }
        client = TriliumClient(baseURL: url, urlSessionConfiguration: .ephemeral)
        try await client.login(password: password, rememberMe: false, totpToken: nil)
        try await client.restoreSession()
        let sandbox = try await client.createNote(CreateNoteRequest(
            parentNoteId: "root", title: "Trinote live test \(UUID().uuidString.prefix(8))", type: "text",
            mime: "text/html", content: "", notePosition: nil, prefix: nil, isProtected: nil, noteId: nil,
            branchId: nil, templateNoteId: nil
        ))
        sandboxNoteId = sandbox.note.noteId
    }

    override func tearDown() async throws {
        if let sandboxNoteId, let client {
            try? await client.deleteNote(sandboxNoteId, eraseNotes: true)
        }
        try await super.tearDown()
    }

    @discardableResult
    private func makeNote(_ title: String, type: String = "text", mime: String = "text/html", content: String = "",
                          parent: String? = nil) async throws -> CreateNoteResponse {
        try await client.createNote(CreateNoteRequest(
            parentNoteId: parent ?? sandboxNoteId!, title: title, type: type, mime: mime, content: content,
            notePosition: nil, prefix: nil, isProtected: nil, noteId: nil, branchId: nil, templateNoteId: nil
        ))
    }

    // MARK: - Version and routes

    func testServerReportsItsVersion() async throws {
        let info = try await client.getAppInfo()
        XCTAssertFalse(info.appVersion.isEmpty)
        let info2 = await client.lastFetchedAppInfo
        XCTAssertEqual(info2?.appVersion, info.appVersion)
        if TriliumServerCompatibility.isAppVersion(info.appVersion, atLeast: "0.107.0") {
            XCTAssertTrue(TriliumServerCompatibility.usesQueryStringRoutes(info2))
        }
        XCTAssertLessThanOrEqual(info.dbVersion ?? 0, TriliumServerCompatibility.testedMaxDbVersion,
                                 "server is newer than the tested ceiling")
        XCTAssertLessThanOrEqual(info.syncVersion ?? 0, TriliumServerCompatibility.testedMaxSyncVersion)
    }

    func testSearchFindsNotesIncludingAwkwardQueries() async throws {
        let token = "zq\(UUID().uuidString.prefix(6).lowercased())"
        let plain = try await makeNote("Plain \(token)", content: "<p>body \(token)</p>")
        let cpp = try await makeNote("C++ & friends \(token)", content: "<p>C++ notes</p>")

        let ids = try await client.searchNoteIds(query: token, ancestorNoteId: nil)
        XCTAssertTrue(ids.contains(plain.note.noteId))
        XCTAssertTrue(ids.contains(cpp.note.noteId))

        let scoped = try await client.searchNoteIds(query: token, ancestorNoteId: sandboxNoteId)
        XCTAssertEqual(Set(scoped), Set([plain.note.noteId, cpp.note.noteId]))

        // `+` and `&` must reach the server as themselves.
        let plusIds = try await client.searchNoteIds(query: "\"C++ & friends\" \(token)", ancestorNoteId: nil)
        XCTAssertEqual(plusIds, [cpp.note.noteId])

        let quick = try await client.quickSearchResults(query: token)
        XCTAssertTrue(quick.contains { $0.noteId == plain.note.noteId })

        let titles = try await client.searchNoteIdTitles(query: token, limit: 10)
        XCTAssertEqual(titles.count, 2)

        let full = try await client.searchNotes(query: token, fastSearch: false, includeArchived: false,
                                                ancestorNoteId: nil, orderBy: nil, orderDirection: nil, limit: 10)
        XCTAssertEqual(full.results.count, 2)

        let lint = try await client.lintSearchQuery("#label = ")
        XCTAssertNotNil(lint)
    }

    func testMovingANoteUnderAnother() async throws {
        let target = try await makeNote("Target")
        let child = try await makeNote("Moving child")
        try await client.moveBranchToParent(branchId: child.branch.branchId, parentBranchId: target.branch.branchId)
        let moved = try await client.getNote(child.note.noteId)
        XCTAssertEqual(moved.parentNoteIds, [target.note.noteId])
    }

    func testMovingANoteIntoItselfIsRefused() async throws {
        let parent = try await makeNote("Parent")
        let child = try await makeNote("Child", parent: parent.note.noteId)
        do {
            try await client.moveBranchToParent(branchId: parent.branch.branchId, parentBranchId: child.branch.branchId)
            XCTFail("A cycle must be refused")
        } catch {
            // Refused, as Trilium refuses a move into the note's own subtree.
        }
    }

    // MARK: - Text notes keep Trilium 0.108 markup

    func testTheServerKeepsBlockIdsAsidesAndColumns() async throws {
        let html = #"<h2 data-trilium-block-id="h1abc" data-trilium-collapsed="true">Title</h2>"#
            + #"<p data-trilium-block-id="p2xyz">Body</p>"#
            + #"<aside data-position="wrap-right" style="background-color:#555555;--aside-width:12em;"><p>Side</p></aside>"#
            + #"<div class="trilium-multicolumn-layout" data-trilium-column-ratios="1-3"><div class="trilium-multicolumn-column"><p>L</p></div><div class="trilium-multicolumn-column"><p>R</p></div></div>"#
        let note = try await makeNote("Markup")
        try await client.updateNoteContent(note.note.noteId, content: Data(html.utf8), contentType: "text/html")
        let back = String(decoding: try await client.getNoteContent(note.note.noteId), as: UTF8.self)
        for needle in [#"data-trilium-block-id="h1abc""#, #"data-trilium-collapsed="true""#, #"data-position="wrap-right""#,
                       "--aside-width:12em", #"data-trilium-column-ratios="1-3""#, "trilium-multicolumn-column"] {
            XCTAssertTrue(back.contains(needle), "server dropped \(needle): \(back)")
        }
    }

    // MARK: - Handwriting notes

    func testAHandwritingNoteRoundTrips() async throws {
        let doc = #"{"version":2,"paper":"ruled","layout":"pages","objects":[{"id":"s1","w":3,"p":[1000,2000,128,50,0,0]}]}"#
        let note = try await makeNote("Ink", type: "code", mime: HandwritingNote.mime, content: doc)
        let fetched = try await client.getNote(note.note.noteId)
        XCTAssertEqual(fetched.type, "code")
        XCTAssertEqual(fetched.mime, HandwritingNote.mime)
        let added = #"{"version":2,"paper":"ruled","layout":"pages","objects":[{"id":"s1","w":3,"p":[1000,2000,128,50,0,0]},{"id":"s2","at":1,"w":3,"p":[0,0,128,10,10,0]}]}"#
        try await client.updateNoteContent(note.note.noteId, content: Data(added.utf8), contentType: HandwritingNote.mime)
        let back = String(decoding: try await client.getNoteContent(note.note.noteId), as: UTF8.self)
        XCTAssertEqual(back, added)
        XCTAssertTrue(HandwritingNote.isUsableDocument(back))

        // The preview picture is an attachment like a canvas note's.
        _ = try await client.createAttachment(CreateAttachmentRequest(
            ownerId: note.note.noteId, role: "image", mime: "image/svg+xml",
            title: HandwritingNote.exportAttachmentTitle,
            content: #"<svg xmlns="http://www.w3.org/2000/svg" width="1" height="1"></svg>"#, position: 0
        ))
        let attachments = try await client.getNoteAttachments(note.note.noteId)
        XCTAssertTrue(attachments.contains { $0.title == HandwritingNote.exportAttachmentTitle && $0.mime == "image/svg+xml" })
    }

    // MARK: - Sync

    func testSyncPullSeesCreatedChangedAndDeletedNotes() async throws {
        let instanceId = "trinote-live-\(UUID().uuidString.prefix(8))"
        let start = try await client.syncCheck().maxEntityChangeId

        let note = try await makeNote("Synced", content: "<p>one</p>")
        var changes = try await pullAll(instanceId: instanceId, from: start)
        XCTAssertTrue(changes.contains { $0.entityName == "notes" && $0.entityId == note.note.noteId })
        XCTAssertTrue(changes.contains { $0.entityName == "branches" && $0.entityId == note.branch.branchId })
        XCTAssertTrue(changes.contains { $0.entityName == "blobs" })

        let afterCreate = try await client.syncCheck().maxEntityChangeId
        try await client.updateNoteContent(note.note.noteId, content: Data("<p>two</p>".utf8), contentType: "text/html")
        changes = try await pullAll(instanceId: instanceId, from: afterCreate)
        XCTAssertTrue(changes.contains { $0.entityName == "notes" && $0.entityId == note.note.noteId })

        let afterEdit = try await client.syncCheck().maxEntityChangeId
        try await client.deleteNote(note.note.noteId, eraseNotes: false)
        changes = try await pullAll(instanceId: instanceId, from: afterEdit)
        XCTAssertTrue(changes.contains { $0.entityName == "branches" && $0.entityId == note.branch.branchId })

        // Trilium 0.108: the in-app help became virtual and never syncs.
        let all = try await pullAll(instanceId: instanceId, from: 0)
        XCTAssertFalse(all.contains { $0.entityId.hasPrefix("_help") })
    }

    private func pullAll(instanceId: String, from start: Int64) async throws -> [SyncPullResponse.EntityChange] {
        var last = start
        var all: [SyncPullResponse.EntityChange] = []
        for _ in 0..<200 {
            let page = try await client.syncPull(instanceId: instanceId, lastEntityChangeId: last)
            all.append(contentsOf: page.entityChanges)
            if page.maxEntityChangeId <= last || page.outstandingPullCount == 0 {
                break
            }
            last = page.maxEntityChangeId
        }
        return all
    }
}
