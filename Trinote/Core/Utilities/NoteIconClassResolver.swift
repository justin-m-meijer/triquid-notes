import Foundation

/// Resolves the effective Trilium `#iconClass` for display, including template and inheritable labels.
enum NoteIconClassResolver {

    /// The icon Trilium derives for a text note without one of its own (`getNoteIcon` in Trilium's
    /// `packages/commons/src/lib/notes.ts`): a place on a map as the pin (`#geolocation`, `#mapPosition`) or the
    /// shape it draws (`#geoShape`, `#mapShape`), then a clipping by `#clipType`, a recorded meeting and a calendar
    /// event. These outrank the folder icon.
    static func geoDefaultIconClass(isTextNote: Bool, labelValue: (String) -> String?) -> String? {
        guard isTextNote else { return nil }
        if let location = labelValue("geolocation"), !location.trimmingCharacters(in: .whitespaces).isEmpty {
            return "bx bx-pin"
        }
        // Trilium 0.108: the same two labels on a map drawn over an image (`#mapPosition`, `#mapShape`).
        if let position = labelValue("mapPosition"), !position.trimmingCharacters(in: .whitespaces).isEmpty {
            return "bx bx-pin"
        }
        let shape = [labelValue("geoShape"), labelValue("mapShape")]
            .compactMap { $0?.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty }
        if let shape {
            switch shape.split(separator: ":", maxSplits: 1).first.map(String.init) {
            case "polygon": return "bx bx-shape-polygon"
            case "circle": return "bx bx-shape-circle"
            default: return "bx bx-vector"
            }
        }
        // Trilium 0.107+ draws a web clipping by its `#clipType` (the clipper no longer writes an icon), a
        // recorded meeting and a calendar event by what they are.
        if let clipType = labelValue("clipType"), let icon = clipTypeIcons[clipType] {
            return icon
        }
        if labelValue("meetingRecording") != nil {
            return "bx bx-conversation"
        }
        if hasEventStartDate(labelValue: labelValue) {
            return "bx bx-calendar-event"
        }
        return nil
    }

    /// Trilium's `CLIP_TYPE_ICONS`: a note made by the web clipper or the share target, by its `#clipType`.
    static let clipTypeIcons: [String: String] = [
        "clippings": "bx bx-paperclip",
        "page": "bx bx-globe",
        "note": "bx bx-bookmark",
        "tabs": "bx bx-window-alt",
        "share": "bx bx-share",
    ]

    /// Trilium's `getEventStartDate`: `#startDate`, or the label `#calendar:startDate` names.
    private static func hasEventStartDate(labelValue: (String) -> String?) -> Bool {
        if let custom = labelValue("calendar:startDate"), !custom.isEmpty,
           let value = labelValue(custom), !value.isEmpty {
            return true
        }
        return !(labelValue("startDate") ?? "").isEmpty
    }

    /// Trilium 0.108 handwriting notes are `code` notes of this MIME type.
    static let handwritingMime = "application/vnd.triliumnotes.handwriting+json"
    static let handwritingIconClass = "bx bx-pencil"

    struct ParentNoteContext: Sendable {
        let attributes: [AttributeItem]
        let parentNoteIds: [String]
    }

    /// Own `#iconClass`, else template `#iconClass`, else the nearest inheritable `#iconClass` on an ancestor.
    static func effectiveIconClass(
        noteId: String,
        ownIconClass: String?,
        templateRelationValue: String?,
        parentNoteProvider: (String) -> ParentNoteContext?,
        templateIconClassProvider: (String) -> String?
    ) -> String? {
        if let own = BoxiconsResolver.usableIconClass(from: ownIconClass) {
            return own
        }

        if let templateTarget = templateRelationValue?.trimmingCharacters(in: .whitespacesAndNewlines),
           !templateTarget.isEmpty,
           let templateIcon = templateIconClassProvider(templateTarget) {
            return templateIcon
        }

        var visited = Set<String>([noteId])
        var queue = parentNoteProvider(noteId)?.parentNoteIds ?? []

        while let parentId = queue.first {
            queue.removeFirst()
            guard visited.insert(parentId).inserted else { continue }
            guard let parent = parentNoteProvider(parentId) else { continue }

            if let inherited = parent.attributes.first(where: {
                $0.type == .label && $0.name == "iconClass" && $0.isInheritable
            }).flatMap({ BoxiconsResolver.usableIconClass(from: $0.value) }) {
                return inherited
            }

            queue.append(contentsOf: parent.parentNoteIds)
        }

        return nil
    }
}
