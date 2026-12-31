import XCTest
import SwiftData
@testable import Trinote

/// Note lists and sidebar counts against a synthetic 10,000-note cache, so large Trilium databases stay fast.
/// The fixture: 20 notebooks under root, one of them ("big") with 2,000 notes; every 10th text note has a
/// checkbox (every 20th an open one), every 10th is long, 40 are edited today and 16 carry `#todo`.
final class NoteListPerformanceTests: XCTestCase {
    static let profileId = "perf"
    static let noteCount = 10_000
    static let bigNotebookChildren = 2_000
    nonisolated(unsafe) static var container: ModelContainer!
    nonisolated(unsafe) static var expected = (allNotes: 0, today: 0, todo: 0)

    override class func setUp() {
        super.setUp()
        let schema = Schema([
            ServerProfile.self, CachedNote.self, CachedBranch.self, CachedAttribute.self, RecentNote.self,
            OpenNoteTab.self, FavoriteNote.self, RecentSearch.self, DraftContent.self, PendingNoteCreation.self,
            PendingNoteBodyUpload.self, PendingBranchMove.self, PendingNoteDeletion.self, PendingAttachmentImport.self,
            SyncStatus.self, CachedImageData.self, CacheExcludedRootNote.self,
        ])
        container = try! ModelContainer(for: schema, configurations: [ModelConfiguration(isStoredInMemoryOnly: true)])
        expected = try! buildFixture(in: ModelContext(container))
    }

    // MARK: - Fixture

    private static func tridate(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        formatter.timeZone = TimeZone(identifier: "UTC")
        return formatter.string(from: date).replacingOccurrences(of: "T", with: " ")
    }

    static func body(_ index: Int) -> String {
        var html = "<h2>Note \(index)</h2>"
        // Every 10th note is long (~40 KB), as meeting logs and clipped pages are.
        for paragraph in 0..<(index % 10 == 5 ? 240 : 12) {
            html += "<p>Paragraph \(paragraph) of note \(index): some ordinary text with <strong>bold</strong> and <a href=\"#root/n\(index)\">a link</a> to fill the body.</p>"
        }
        if index % 10 == 0 {
            let open = index % 20 == 0
            html += "<ul class=\"todo-list\"><li><label class=\"todo-list__label\"><input type=\"checkbox\" disabled=\"disabled\"\(open ? "" : " checked=\"checked\"")><span>Item</span></label></li></ul>"
        }
        return html
    }

    /// Inserts the notes and returns the counts the lists should show.
    private static func buildFixture(in context: ModelContext) throws -> (allNotes: Int, today: Int, todo: Int) {
        let now = Date.now
        let startOfDay = Calendar.current.startOfDay(for: now)
        let notebooks = (0..<20).map { $0 == 0 ? "big" : "nb\($0)" }
        var childrenOf: [String: [String]] = [:]
        var parentOf: [String: String] = [:]
        for index in 0..<(noteCount - notebooks.count) {
            let parent = index < bigNotebookChildren ? "big" : notebooks[1 + index % (notebooks.count - 1)]
            let id = "n\(index)"
            childrenOf[parent, default: []].append(id)
            parentOf[id] = parent
        }
        childrenOf["root"] = notebooks
        for notebook in notebooks { parentOf[notebook] = "root" }

        var today = 0, todo = 0
        var todoLabelled: Set<String> = []
        func insertNote(_ id: String, index: Int, isNotebook: Bool) {
            let children = childrenOf[id] ?? []
            // Spread over the last two years; 40 notes edited today (after midnight, before now).
            let edited: Date
            if !isNotebook, index % 250 == 7, now.timeIntervalSince(startOfDay) > 120 {
                edited = startOfDay.addingTimeInterval(Double(index % 60) + 60)
                today += 1
            } else {
                edited = startOfDay.addingTimeInterval(-Double(index + 1) * 6_000)
            }
            let isText = isNotebook || index % 7 != 3
            let note = CachedNote(
                noteId: id,
                title: isNotebook ? "Notebook \(id)" : "Note \(index)",
                noteType: isText ? "text" : "code",
                mime: isText ? "text/html" : "text/plain",
                parentNoteIds: [parentOf[id] ?? "root"],
                childNoteIds: children,
                parentBranchIds: ["\(parentOf[id] ?? "root")_\(id)"],
                childBranchIds: children.map { "\(id)_\($0)" },
                content: Data((isNotebook ? "<p>Notebook</p>" : isText ? body(index) : "let x = \(index)\n// [ ] not a checkbox").utf8),
                contentFetchedAt: now,
                utcDateModified: tridate(edited),
                serverProfileId: profileId
            )
            context.insert(note)
            if !isNotebook, isText, index % 20 == 0 { todo += 1 }
            if !isNotebook, index % 650 == 1 {
                todoLabelled.insert(id)
                if !(isText && index % 20 == 0) { todo += 1 }
            }
        }
        context.insert(CachedNote(noteId: "root", title: "root", noteType: "text", mime: "text/html", childNoteIds: notebooks,
                                  childBranchIds: notebooks.map { "root_\($0)" }, serverProfileId: profileId))
        for (offset, notebook) in notebooks.enumerated() { insertNote(notebook, index: 1_000_000 + offset, isNotebook: true) }
        for index in 0..<(noteCount - notebooks.count) { insertNote("n\(index)", index: index, isNotebook: false) }
        for (parent, children) in childrenOf {
            for (position, child) in children.enumerated() {
                context.insert(CachedBranch(branchId: "\(parent)_\(child)", noteId: child, parentNoteId: parent,
                                            notePosition: (position + 1) * 10, serverProfileId: profileId))
            }
        }
        for index in stride(from: 0, to: noteCount - notebooks.count, by: 20) {
            context.insert(CachedAttribute(attributeId: "icon\(index)", noteId: "n\(index)", type: "label", name: "iconClass",
                                           value: "bx bx-star", serverProfileId: profileId))
        }
        for index in stride(from: 5, to: noteCount - notebooks.count, by: 50) {
            context.insert(CachedAttribute(attributeId: "color\(index)", noteId: "n\(index)", type: "label", name: "color",
                                           value: "#ff0000", serverProfileId: profileId))
        }
        for id in todoLabelled {
            context.insert(CachedAttribute(attributeId: "todo\(id)", noteId: id, type: "label", name: "todo", value: "",
                                           serverProfileId: profileId))
        }
        try context.save()
        return (noteCount, today, todo)
    }

    // MARK: - Helpers

    private func loader() -> NoteListLoader {
        NoteListLoader(modelContainer: Self.container)
    }

    /// Runs `work` on the loader's own executor and waits, so `measure` can time async calls.
    private func run<T: Sendable>(_ work: @escaping @Sendable () async throws -> T) -> T? {
        let done = expectation(description: "loaded")
        nonisolated(unsafe) var result: T?
        Task.detached {
            result = try? await work()
            done.fulfill()
        }
        wait(for: [done], timeout: 120)
        return result
    }

    private func load(_ source: NoteListSource, order: NoteListOrder = .edited) -> NoteListContent? {
        let loader = loader()
        return run {
            try await loader.load(source, profileId: Self.profileId, order: order, inboxNoteId: nil, favoriteIds: [], recentIds: [])
        }
    }

    private var options: XCTMeasureOptions {
        let options = XCTMeasureOptions()
        options.iterationCount = 5
        return options
    }

    // MARK: - Results

    func testListsShowTheSameNotes() throws {
        let counts = loader()
        let sidebar = run { try await counts.counts(profileId: Self.profileId, inboxNoteId: nil, favoriteCount: 0) }
        XCTAssertEqual(sidebar?.allNotes, Self.expected.allNotes)
        XCTAssertEqual(sidebar?.todo, Self.expected.todo)

        let all = try XCTUnwrap(load(.allNotes))
        XCTAssertEqual(all.rows.count, 300, "smart folders show the 300 most recently edited")
        XCTAssertEqual(all.rows.map(\.modified), all.rows.map(\.modified).sorted { ($0 ?? .distantPast) > ($1 ?? .distantPast) })
        XCTAssertFalse(all.rows.contains { $0.noteId == "root" })

        let today = try XCTUnwrap(load(.today))
        XCTAssertEqual(today.rows.count, Self.expected.today)

        let todo = try XCTUnwrap(load(.todo))
        XCTAssertEqual(todo.rows.count, min(Self.expected.todo, 300))
        XCTAssertTrue(todo.rows.contains { $0.noteId == "n20" }, "open checkbox")
        XCTAssertFalse(todo.rows.contains { $0.noteId == "n10" }, "only ticked checkboxes")
        XCTAssertTrue(todo.rows.contains { $0.noteId == "n651" }, "#todo label")

        let big = try XCTUnwrap(load(.notebook(noteId: "big", title: "big"), order: .manual))
        XCTAssertEqual(big.rows.count, Self.bigNotebookChildren)
        XCTAssertEqual(big.rows.first?.noteId, "n0")
        XCTAssertEqual(big.rows.first?.iconClass, "bx bx-star")
        XCTAssertTrue(big.rows.first?.preview.hasPrefix("Note 0 Paragraph 0") ?? false, big.rows.first?.preview ?? "")

        let loader = loader()
        let firstRows = try XCTUnwrap(run {
            try await loader.load(.notebook(noteId: "big", title: "big"), profileId: Self.profileId, order: .manual,
                                  inboxNoteId: nil, favoriteIds: [], recentIds: [], previewLimit: 60)
        })
        XCTAssertTrue(firstRows.previewsPending)
        XCTAssertEqual(firstRows.rows.map(\.noteId), big.rows.map(\.noteId))
        XCTAssertEqual(firstRows.rows.prefix(60).map(\.preview), big.rows.prefix(60).map(\.preview))
        XCTAssertEqual(firstRows.rows[60].preview, "")
        XCTAssertFalse(big.previewsPending)

        let root = try XCTUnwrap(load(.notebook(noteId: "root", title: "root"), order: .manual))
        XCTAssertEqual(root.folders.count, 20)
        XCTAssertEqual(root.folders.first?.childCount, Self.bigNotebookChildren)
    }

    func testLongBodyPreviewMatchesTheWholeBody() {
        let long = Self.body(5)
        XCTAssertNotNil(NoteListLoader.htmlHead(long), "the fixture's long notes take the short path")
        let whole = NotePlainText.fromHTML(long).split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: " ")
        XCTAssertEqual(NoteListLoader.preview(noteType: "text", body: long), String(whole.prefix(220)))
        let styled = "<style>p { color: red }</style>" + long
        XCTAssertNil(NoteListLoader.htmlHead(styled), "a style block could be cut open")
    }

    /// Rows cached before the flag existed get it on the first Todo read.
    func testMissingTodoFlagsAreFilledIn() throws {
        let context = ModelContext(Self.container)
        let id = "n40"
        let profileId = Self.profileId
        let note = try XCTUnwrap(context.fetch(FetchDescriptor<CachedNote>(predicate: #Predicate { $0.noteId == id && $0.serverProfileId == profileId })).first)
        note.hasOpenTodo = nil
        try context.save()
        let loader = loader()
        let counts = run { try await loader.counts(profileId: Self.profileId, inboxNoteId: nil, favoriteCount: 0) }
        XCTAssertEqual(counts?.todo, Self.expected.todo)
        let check = ModelContext(Self.container)
        XCTAssertEqual(try check.fetch(FetchDescriptor<CachedNote>(predicate: #Predicate { $0.noteId == id && $0.serverProfileId == profileId })).first?.hasOpenTodo, true)
    }

    func testOpenTodoFlagFollowsTheBody() {
        let note = CachedNote(noteId: "t", title: "t", noteType: "text", mime: "text/html", serverProfileId: "p")
        XCTAssertEqual(note.hasOpenTodo, false)
        CacheStore.storeBody(Data(#"<ul><li><input type="checkbox">a</li></ul>"#.utf8), in: note, utcDateModified: nil, contentBlobId: nil)
        XCTAssertEqual(note.hasOpenTodo, true)
        CacheStore.storeBody(Data(#"<ul><li><input type="checkbox" checked="checked">a</li></ul>"#.utf8), in: note, utcDateModified: nil, contentBlobId: nil)
        XCTAssertEqual(note.hasOpenTodo, false)
        let code = CachedNote(noteId: "c", title: "c", noteType: "code", mime: "text/html",
                              content: Data(#"<input type="checkbox">"#.utf8), serverProfileId: "p")
        XCTAssertEqual(code.hasOpenTodo, false, "only text notes have checkboxes")
    }

    // MARK: - Timings

    func testPerformanceSidebarCounts() {
        let loader = loader()
        measure(metrics: [XCTClockMetric()], options: options) {
            _ = run { try await loader.counts(profileId: Self.profileId, inboxNoteId: nil, favoriteCount: 0) }
        }
    }

    func testPerformanceAllNotes() {
        measure(metrics: [XCTClockMetric()], options: options) { _ = load(.allNotes) }
    }

    func testPerformanceToday() {
        measure(metrics: [XCTClockMetric()], options: options) { _ = load(.today) }
    }

    func testPerformanceTodo() {
        measure(metrics: [XCTClockMetric()], options: options) { _ = load(.todo) }
    }

    func testPerformanceBigNotebook() {
        measure(metrics: [XCTClockMetric()], options: options) { _ = load(.notebook(noteId: "big", title: "big"), order: .manual) }
    }

    /// What a freshly opened notebook shows first: every row, previews for the top 60 (`NoteListView.firstPreviews`).
    func testPerformanceBigNotebookFirstRows() {
        let loader = loader()
        measure(metrics: [XCTClockMetric()], options: options) {
            _ = run {
                try await loader.load(.notebook(noteId: "big", title: "big"), profileId: Self.profileId, order: .manual,
                                      inboxNoteId: nil, favoriteIds: [], recentIds: [], previewLimit: 60)
            }
        }
    }

    func testPerformanceNotebookTree() {
        let loader = loader()
        measure(metrics: [XCTClockMetric()], options: options) {
            _ = run { try await loader.notebookTree(profileId: Self.profileId) }
        }
    }
}
