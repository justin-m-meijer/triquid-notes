import XCTest
@testable import Trinote

@MainActor
final class NoteStackTests: XCTestCase {

    private func note(_ id: String, openTabId: String? = nil) -> NoteDestination {
        NoteDestination(noteId: id, title: id, openTabId: openTabId)
    }

    // MARK: - Levels

    func testPushFromLevelReplacesThatLevelsDestination() {
        let stack = NoteStack()
        stack.push(.subtree(noteId: "a", title: "A", level: 1), fromLevel: 0)
        stack.push(.note(note("n1")), fromLevel: 1)
        stack.push(.note(note("n2")), fromLevel: 1)

        XCTAssertEqual(stack.path.count, 2)
        XCTAssertEqual(stack.path.last?.noteDestination?.noteId, "n2")
    }

    func testPopToLevelKeepsLowerLevels() {
        let stack = NoteStack()
        stack.push(.subtree(noteId: "a", title: "A", level: 1), fromLevel: 0)
        stack.push(.note(note("n1")), fromLevel: 1)

        stack.popToLevel(1)
        XCTAssertEqual(stack.path.count, 1)
        XCTAssertTrue(stack.hasDestination(aboveLevel: 0))
        XCTAssertFalse(stack.hasDestination(aboveLevel: 1))
    }

    func testOpeningTheSameNoteTwiceGivesDistinctRoutes() {
        XCTAssertNotEqual(NoteRoute.note(note("n1")), NoteRoute.note(note("n1")))
    }

    // MARK: - Split layout

    func testDrillingDownKeepsTheOpenNote() {
        let stack = NoteStack()
        stack.push(.note(note("n1")))
        stack.push(.subtree(noteId: "a", title: "A", level: 1), fromLevel: 0)

        XCTAssertEqual(stack.subtreePath.count, 1)
        XCTAssertEqual(stack.topNoteDestination?.noteId, "n1")
    }

    func testSidebarPopKeepsTheOpenNote() {
        let stack = NoteStack()
        stack.push(.subtree(noteId: "a", title: "A", level: 1), fromLevel: 0)
        stack.push(.note(note("n1")), fromLevel: 1)

        stack.subtreePath = []
        XCTAssertEqual(stack.path.count, 1)
        XCTAssertEqual(stack.topNoteDestination?.noteId, "n1")
    }

    // MARK: - Shown note

    func testCurrentNoteIsTheTopRouteUntilTheDetailSwitches() {
        let stack = NoteStack()
        XCTAssertNil(stack.currentNote)

        let pushed = note("n1", openTabId: "t1")
        stack.push(.note(pushed))
        XCTAssertEqual(stack.currentNote, NoteStack.ShownNote(noteId: "n1", openTabId: "t1"))

        stack.recordShownNote(.init(noteId: "n2", openTabId: "t2"), forRoute: pushed.routeId)
        XCTAssertEqual(stack.currentNote, NoteStack.ShownNote(noteId: "n2", openTabId: "t2"))
    }

    func testShownNoteIsForgottenWhenItsRouteIsPopped() {
        let stack = NoteStack()
        let pushed = note("n1")
        stack.push(.note(pushed))
        stack.recordShownNote(.init(noteId: "n2", openTabId: nil), forRoute: pushed.routeId)

        stack.popToLevel(0)
        XCTAssertTrue(stack.shownNotes.isEmpty)
    }

    func testReportFromARouteNotOnThePathIsIgnored() {
        let stack = NoteStack()
        stack.recordShownNote(.init(noteId: "n2", openTabId: nil), forRoute: UUID())
        XCTAssertTrue(stack.shownNotes.isEmpty)
    }
}
