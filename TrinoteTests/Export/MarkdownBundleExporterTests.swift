import XCTest
import SwiftData
@testable import Trinote

@MainActor
final class MarkdownBundleExporterTests: XCTestCase {
    private var context: ModelContext!

    override func setUp() async throws {
        let container = try ModelContainer(
            for: Schema([CachedNote.self, CachedAttribute.self, CachedImageData.self]),
            configurations: [ModelConfiguration(isStoredInMemoryOnly: true)]
        )
        context = ModelContext(container)
        func note(_ id: String, _ title: String, _ html: String?, children: [String] = [], type: String = "text", mime: String = "text/html", protected: Bool = false) {
            context.insert(CachedNote(noteId: id, title: title, noteType: type, mime: mime, isProtected: protected,
                                      childNoteIds: children, content: html.map { Data($0.utf8) }, serverProfileId: "p"))
        }
        note("root1", "Projects", "<p>See <a href=\"#root/root1/plan\">the plan</a>.</p>", children: ["plan", "plan2", "secret", "code"])
        note("plan", "Plan: Q4", "<p>Back to <a href=\"#root/root1\">Projects</a> <img src=\"api/attachments/img1/image/x.png\"></p>")
        note("plan2", "plan: q4", nil)
        note("secret", "Secret", "<p>hidden</p>", protected: true)
        note("code", "script", "print(1)", type: "code", mime: "text/x-python")
        context.insert(CachedAttribute(attributeId: "a1", noteId: "plan", type: "label", name: "status", value: "todo", serverProfileId: "p"))
        context.insert(CachedImageData(entityId: "img1", entityType: "attachments", data: Data([1, 2, 3]), mime: "image/png", serverProfileId: "p"))
        try context.save()
    }

    private func text(_ wrapper: FileWrapper, _ path: String...) -> String? {
        var node = wrapper
        for component in path {
            guard let next = node.fileWrappers?[component] else { return nil }
            node = next
        }
        return node.regularFileContents.map { String(decoding: $0, as: UTF8.self) }
    }

    func testLayoutLinksImagesAndFrontMatter() throws {
        let (bundle, summary) = try MarkdownBundleExporter(context: context, profileId: "p").export(rootNoteId: "root1")
        XCTAssertEqual(summary, .init(notes: 4, images: 1, withoutContent: 1))
        XCTAssertEqual(bundle.preferredFilename, "Projects")

        let root = try XCTUnwrap(text(bundle, "Projects.md"))
        XCTAssertTrue(root.hasPrefix("---\ntitle: \"Projects\"\ntrilium_id: root1\ntype: text\n---\n\n"))
        XCTAssertTrue(root.contains("See [the plan](Projects/Plan-%20Q4.md)."), root)

        let plan = try XCTUnwrap(text(bundle, "Projects", "Plan- Q4.md"))
        XCTAssertTrue(plan.contains("labels:\n  - \"status=todo\""), plan)
        XCTAssertTrue(plan.contains("[Projects](../Projects.md)"), plan)
        XCTAssertTrue(plan.contains("![](../_assets/img1.png)"), plan)

        // Same name in a case-insensitive file system gets a suffix.
        XCTAssertNotNil(text(bundle, "Projects", "plan- q4 (2).md"))
        // Code notes become fenced blocks; protected notes are left out.
        XCTAssertEqual(text(bundle, "Projects", "script.md")?.hasSuffix("```python\nprint(1)\n```\n"), true)
        XCTAssertNil(text(bundle, "Projects", "Secret.md"))
        XCTAssertEqual(bundle.fileWrappers?["_assets"]?.fileWrappers?["img1.png"]?.regularFileContents, Data([1, 2, 3]))
    }

    func testMissingNoteThrows() {
        XCTAssertThrowsError(try MarkdownBundleExporter(context: context, profileId: "p").export(rootNoteId: "nope"))
    }

    func testFileAndFolderNamesNeverCollide() {
        var used: Set<String> = []
        let first = MarkdownBundleExporter.uniqueName("X.md", used: &used)   // file X.md.md, folder X.md
        let second = MarkdownBundleExporter.uniqueName("X", used: &used)     // file X.md would clash
        XCTAssertEqual(first, "X.md")
        XCTAssertEqual(second, "X (2)")
    }

    func testSafeFilenames() {
        XCTAssertEqual(MarkdownBundleExporter.safeFilename("a/b:c?"), "a-b-c-")
        XCTAssertEqual(MarkdownBundleExporter.safeFilename("..hidden"), "hidden")
        XCTAssertEqual(MarkdownBundleExporter.safeFilename("   "), "Untitled")
    }
}
