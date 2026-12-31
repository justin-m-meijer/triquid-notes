import Foundation

/// A journal note's date in the reader's own language, read from its Trilium label
/// (`#dateNote=2026-11-27`, `#monthNote=2026-11`, `#yearNote=2026`) rather than its title,
/// so it is the same whatever title pattern the server uses ("27 - Friday", "2026-11-27", …).
enum JournalDateTitle {
    /// "vrijdag 27 november" (the year added when it is not this year), "november 2026", "2026";
    /// nil when the labels hold no date this can read (week and quarter notes keep their title).
    static func display(
        dateNote: String?,
        monthNote: String?,
        yearNote: String?,
        now: Date = .now,
        calendar: Calendar = .current,
        locale: Locale = .current
    ) -> String? {
        if let dateNote, let date = date(from: dateNote, parts: 3, calendar: calendar) {
            var style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
                .weekday(.wide).day().month(.wide)
            if calendar.component(.year, from: date) != calendar.component(.year, from: now) {
                style = style.year()
            }
            return date.formatted(style)
        }
        if let monthNote, let date = date(from: monthNote, parts: 2, calendar: calendar) {
            return date.formatted(
                Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone).month(.wide).year()
            )
        }
        if let yearNote, yearNote.count == 4, Int(yearNote) != nil {
            return yearNote
        }
        return nil
    }

    /// `yyyy-MM-dd` (parts 3) or `yyyy-MM` (parts 2) as a local date; nil for anything else.
    private static func date(from value: String, parts: Int, calendar: Calendar) -> Date? {
        let numbers = value.split(separator: "-").map { Int($0) }
        guard numbers.count == parts, numbers.allSatisfy({ $0 != nil }) else { return nil }
        var components = DateComponents()
        components.year = numbers[0]
        components.month = numbers[1]
        components.day = parts == 3 ? numbers[2] : 1
        guard let year = components.year, (1000...9999).contains(year),
              let month = components.month, (1...12).contains(month),
              let date = calendar.date(from: components),
              calendar.component(.day, from: date) == components.day
        else { return nil }
        return date
    }
}
