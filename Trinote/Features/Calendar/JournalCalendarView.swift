import SwiftUI

/// The sidebar's Calendar: pick any day and see its journal note, the notes under it and the notes created that day.
/// A dot marks every day with a journal note or with notes created on it.
/// A day without a journal note gets one from here, as Trilium's own calendar makes it, so the coming days can be
/// planned on the phone (customer request: until now only today's note could be opened).
struct JournalCalendarView: View {
    @Environment(AppState.self) private var appState
    @Environment(NoteStack.self) private var stack

    @State private var selected = Calendar.current.dateComponents([.year, .month, .day], from: .now)
    @State private var visibleMonth = Calendar.current.dateComponents([.year, .month], from: .now)
    /// Journal days (`yyyy-MM-dd`) to their note: the cache, plus the server's answer for the month on screen.
    @State private var dayNotes: [String: String] = [:]
    /// Notes created on each day (`yyyy-MM-dd`) of the months asked about, from the server (oldest first).
    @State private var createdByDay: [String: [NoteIdTitle]] = [:]
    /// Notes last changed on each day after the day they were made (Trilium keeps only the latest change date).
    @State private var editedByDay: [String: [NoteIdTitle]] = [:]
    /// Which notes the days show: all, only the ones created that day, or only the ones edited that day.
    @AppStorage("calendarNoteFilter") private var noteFilter: NoteFilter = .all

    enum NoteFilter: String, CaseIterable, Identifiable {
        case all, created, edited
        var id: String { rawValue }
        var title: String {
            switch self {
            case .all: String(localized: "calendar.filter.all", defaultValue: "All", comment: "Calendar filter: created and edited notes")
            case .created: String(localized: "calendar.filter.created", defaultValue: "Created", comment: "Calendar filter: only notes created that day")
            case .edited: String(localized: "calendar.filter.edited", defaultValue: "Edited", comment: "Calendar filter: only notes edited that day")
            }
        }
    }

    private var showsCreated: Bool { noteFilter != .edited }
    private var showsEdited: Bool { noteFilter != .created }
    @State private var content = DayContent()
    @State private var isCreating = false
    @State private var errorMessage: String?
    /// The failed-create alert's title: the journal note, or a note under it.
    @State private var errorTitle = ""
    /// Day shows one day in full; Week and Month list every day in that range with a journal note or new notes.
    @AppStorage("calendarScope") private var scope: Scope = .day
    @State private var rangeDays: [RangeDay] = []

    enum Scope: String, CaseIterable, Identifiable {
        case day, week, month
        var id: String { rawValue }
        var title: String {
            switch self {
            case .day: String(localized: "Day", comment: "Calendar: show one day")
            case .week: String(localized: "Week", comment: "Calendar: show the selected day's week")
            case .month: String(localized: "Month", comment: "Calendar: show the whole month")
            }
        }
    }

    /// One day in the Week or Month list.
    struct RangeDay: Equatable, Identifiable {
        var day: String
        var date: Date
        var journal: NoteIdTitle?
        var entries: [NoteIdTitle]
        var created: [NoteIdTitle]
        var edited: [NoteIdTitle]
        var id: String { day }
    }

    struct DayContent: Equatable {
        var day = ""
        var journal: NoteIdTitle?
        /// The notes under the day note.
        var entries: [NoteIdTitle] = []
        var isLoaded = false
    }

    private var selectedDate: Date { Calendar.current.date(from: selected) ?? .now }
    private var dayISO: String { TodaysJournalNote.localISODay(selectedDate) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                JournalMonthCalendar(
                    selection: $selected,
                    visibleMonth: $visibleMonth,
                    markedDays: Set(dayNotes.keys)
                        .union(showsCreated ? Set(createdByDay.keys) : [])
                        .union(showsEdited ? Set(editedByDay.keys) : [])
                )
                .frame(maxWidth: .infinity)
                .background(Color.trinoteCard, in: .rect(cornerRadius: 18, style: .continuous))

                // Two compact dropdowns: the range, and which notes.
                HStack(spacing: 10) {
                    dropdown(String(localized: "Show", comment: "Calendar: choose day, week or month"), value: scope.title) {
                        Picker(String(localized: "Show", comment: "Calendar: choose day, week or month"), selection: $scope) {
                            ForEach(Scope.allCases) { Text($0.title).tag($0) }
                        }
                    }
                    dropdown(String(localized: "calendar.filter", defaultValue: "Notes", comment: "Calendar: choose all, created or edited notes"), value: noteFilter.title) {
                        Picker(String(localized: "calendar.filter", defaultValue: "Notes", comment: "Calendar: choose all, created or edited notes"), selection: $noteFilter) {
                            ForEach(NoteFilter.allCases) { Text($0.title).tag($0) }
                        }
                    }
                    Spacer(minLength: 0)
                }

                if scope == .day {
                    dayHeader
                    journalCard
                    if !content.entries.isEmpty {
                        section(String(localized: "In this day's note", comment: "Calendar: notes under the selected day's journal note"), notes: content.entries)
                    }
                    let created = createdNotes(on: dayISO, journal: content.journal, entries: content.entries)
                    if !created.isEmpty {
                        section(String(localized: "Created this day", comment: "Calendar: other notes created on the selected day"), notes: created)
                    }
                    let edited = editedNotes(on: dayISO, journal: content.journal, entries: content.entries)
                    if !edited.isEmpty {
                        section(String(localized: "Edited this day", comment: "Calendar: other notes created or changed on the selected day"), notes: edited, systemImage: "pencil")
                    }
                } else {
                    rangeList
                }
            }
            .padding(16)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(Color.trinoteGround.ignoresSafeArea())
        // Drawn on iPhone too: the month view scrolls inside, and the system large title followed that
        // scroll view and stayed over the calendar.
        .widePageTitle(String(localized: "Calendar", comment: "Sidebar: pick a day and see its journal note"), drawnOnPhone: true)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(String(localized: "Today", comment: "Calendar: jump back to today")) {
                    selected = Calendar.current.dateComponents([.year, .month, .day], from: .now)
                    visibleMonth = Calendar.current.dateComponents([.year, .month], from: .now)
                }
            }
        }
        // Again when the app comes online: a first pass while offline found only the cache.
        .task(id: "\(monthKey)|\(rangeMonthsKey)|\(appState.isOnline)") { await loadMonth() }
        .task(id: dayISO) { await loadDay() }
        .task(id: rangeKey) { loadRange() }
        .alert(
            errorTitle,
            isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }),
            actions: { Button(String(localized: "OK", comment: "Dismiss"), role: .cancel) {} },
            message: { Text(errorMessage ?? "") }
        )
    }

    /// A capsule showing the current choice; tapping it opens the choices with a check by the current one.
    private func dropdown<Content: View>(_ name: String, value: String, @ViewBuilder content: () -> Content) -> some View {
        Menu {
            content()
        } label: {
            HStack(spacing: 6) {
                Text(value)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.trinoteTextPrimary)
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.tint)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 36)
            .background(Color.trinoteCard, in: .capsule)
            .contentShape(.capsule)
        }
        .accessibilityLabel(name)
        .accessibilityValue(value)
    }

    // MARK: - Day

    private var dayHeader: some View {
        Text(selectedDate, format: .dateTime.weekday(.wide).day().month(.wide).year())
            .font(.title3.weight(.semibold))
            .foregroundStyle(Color.trinoteTextPrimary)
            .padding(.horizontal, 4)
    }

    @ViewBuilder
    private var journalCard: some View {
        if let journal = content.journal {
            VStack(spacing: 0) {
                noteRow(journal, systemImage: "calendar", prominent: true)
                Divider().padding(.leading, 48)
                // Another note for this day, under its journal note.
                actionRow(String(localized: "New Note", comment: "Calendar: make a note under the selected day's journal note")) {
                    await createNote(in: journal)
                }
            }
            .background(Color.trinoteCard, in: .rect(cornerRadius: 14, style: .continuous))
        } else if content.isLoaded {
            // Laid out like a day that has its journal note, so the two look alike.
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Image(systemName: "calendar")
                        .font(.system(size: 17))
                        .foregroundStyle(Color.trinoteTextSecondary)
                        .frame(width: 24)
                    Text(String(localized: "No journal note for this day yet.", comment: "Calendar: the selected day has no journal note"))
                        .font(.body)
                        .foregroundStyle(Color.trinoteTextSecondary)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                Divider().padding(.leading, 48)
                actionRow(String(localized: "Create Journal Note", comment: "Calendar: make the selected day's journal note")) {
                    await createJournalNote()
                }
            }
            .background(Color.trinoteCard, in: .rect(cornerRadius: 14, style: .continuous))
        } else {
            ProgressView()
                .frame(maxWidth: .infinity, minHeight: 60)
        }
    }

    /// A "+" row in the day's card that makes a note; a spinner stands in for the "+" while it works.
    private func actionRow(_ title: String, action: @escaping () async -> Void) -> some View {
        Button {
            Task { await action() }
        } label: {
            HStack(spacing: 12) {
                Group {
                    if isCreating { ProgressView() } else { Image(systemName: "plus") }
                }
                .font(.system(size: 17))
                .frame(width: 24)
                Text(title)
                Spacer(minLength: 0)
            }
            .font(.body.weight(.medium))
            .foregroundStyle(.tint)
            .padding(.horizontal, 14)
            .frame(minHeight: 48)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(isCreating)
    }

    private func section(_ title: String, notes: [NoteIdTitle], systemImage: String = "doc.text") -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.footnote.weight(.semibold))
                .textCase(.uppercase)
                .foregroundStyle(Color.trinoteTextSecondary)
                .padding(.horizontal, 4)
            VStack(spacing: 0) {
                ForEach(notes) { note in
                    noteRow(note, systemImage: systemImage, prominent: false)
                    if note.id != notes.last?.id {
                        Divider().padding(.leading, 48)
                    }
                }
            }
            .background(Color.trinoteCard, in: .rect(cornerRadius: 14, style: .continuous))
        }
    }

    private func noteRow(_ note: NoteIdTitle, systemImage: String, prominent: Bool) -> some View {
        Button {
            stack.push(.note(NoteDestination(noteId: note.noteId, title: title(of: note))))
        } label: {
            HStack(spacing: 12) {
                Image(systemName: note.isProtected ? "lock" : systemImage)
                    .font(.system(size: 17))
                    .foregroundStyle(.tint)
                    .frame(width: 24)
                Text(title(of: note))
                    .font(prominent ? .headline : .body)
                    .foregroundStyle(Color.trinoteTextPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.trinoteTextSecondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func title(of note: NoteIdTitle) -> String {
        if note.isProtected, !appState.protectedSessionActive {
            return String(localized: "Protected note", comment: "Calendar: title of a protected note while locked")
        }
        return note.title.isEmpty ? String(localized: "Untitled", comment: "Note without a title") : note.title
    }

    // MARK: - Week and month

    @ViewBuilder
    private var rangeList: some View {
        if rangeDays.isEmpty {
            Text(scope == .week
                 ? String(localized: "No notes created this week.", comment: "Calendar: no journal note and no new notes in the selected week")
                 : String(localized: "No notes created this month.", comment: "Calendar: no journal note and no new notes in the month on screen"))
                .font(.subheadline)
                .foregroundStyle(Color.trinoteTextSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(Color.trinoteCard, in: .rect(cornerRadius: 14, style: .continuous))
        } else {
            ForEach(rangeDays) { item in
                VStack(alignment: .leading, spacing: 8) {
                    // The date opens that day in the Day view.
                    Button {
                        selected = Calendar.current.dateComponents([.year, .month, .day], from: item.date)
                        scope = .day
                    } label: {
                        Text(item.date, format: .dateTime.weekday(.wide).day().month(.wide))
                            .font(.footnote.weight(.semibold))
                            .textCase(.uppercase)
                            .foregroundStyle(Color.trinoteTextSecondary)
                            .padding(.horizontal, 4)
                    }
                    .buttonStyle(.plain)
                    VStack(spacing: 0) {
                        if let journal = item.journal {
                            noteRow(journal, systemImage: "calendar", prominent: true)
                        }
                        ForEach(Array((item.entries + item.created).enumerated()), id: \.element.id) { index, note in
                            if index > 0 || item.journal != nil { Divider().padding(.leading, 48) }
                            noteRow(note, systemImage: "doc.text", prominent: false)
                        }
                        // Edited ones get a pencil, so they read apart from the new notes.
                        ForEach(Array(item.edited.enumerated()), id: \.element.id) { index, note in
                            if index > 0 || item.journal != nil || !(item.entries + item.created).isEmpty {
                                Divider().padding(.leading, 48)
                            }
                            noteRow(note, systemImage: "pencil", prominent: false)
                        }
                    }
                    .background(Color.trinoteCard, in: .rect(cornerRadius: 14, style: .continuous))
                }
            }
        }
    }

    /// The days the Week or Month view covers.
    private var rangeInterval: DateInterval? {
        let calendar = Calendar.current
        switch scope {
        case .day: return nil
        case .week: return calendar.dateInterval(of: .weekOfYear, for: selectedDate)
        case .month:
            let start = calendar.date(from: DateComponents(year: visibleMonth.year, month: visibleMonth.month, day: 1)) ?? .now
            return calendar.dateInterval(of: .month, for: start)
        }
    }

    private var rangeKey: String {
        guard let interval = rangeInterval else { return "day" }
        let marked = dayNotes.count
        let created = createdByDay.values.reduce(0) { $0 + $1.count }
        let edited = editedByDay.values.reduce(0) { $0 + $1.count }
        return "\(scope.rawValue)-\(interval.start.timeIntervalSince1970)-\(marked)-\(created)-\(edited)-\(noteFilter.rawValue)"
    }

    /// The days in range with a journal note (the month's server list already merged into `dayNotes`), the notes
    /// under it, and the notes created that day.
    private func loadRange() {
        guard let interval = rangeInterval, let profileId = appState.activeProfile?.id else {
            if !rangeDays.isEmpty { rangeDays = [] }
            return
        }
        let calendar = Calendar.current
        let persistence = PersistenceManager.shared
        var result: [RangeDay] = []
        var date = interval.start
        while date < interval.end {
            let day = TodaysJournalNote.localISODay(date)
            let journalId = dayNotes[day]
                ?? persistence.cachedNoteIds(withLabel: "dateNote", value: day, serverProfileId: profileId).first
            var journal: NoteIdTitle?
            var entries: [NoteIdTitle] = []
            if let journalId {
                let cached = try? persistence.fetchCachedNote(id: journalId, serverProfileId: profileId)
                let children = (try? persistence.fetchCachedChildren(parentNoteId: journalId, serverProfileId: profileId)) ?? []
                journal = NoteIdTitle(noteId: journalId, title: cached?.title ?? day, isProtected: cached?.isProtected ?? false)
                entries = children.map { NoteIdTitle(noteId: $0.1.noteId, title: $0.1.title, isProtected: $0.1.isProtected) }
            }
            let created = createdNotes(on: day, journal: journal, entries: entries)
            let edited = editedNotes(on: day, journal: journal, entries: entries)
            if journal != nil || !created.isEmpty || !edited.isEmpty {
                result.append(RangeDay(day: day, date: date, journal: journal, entries: entries, created: created, edited: edited))
            }
            guard let next = calendar.date(byAdding: .day, value: 1, to: date) else { break }
            date = next
        }
        if result != rangeDays { rangeDays = result }
    }

    /// The notes created on `day`, without its journal note and the notes already listed under it.
    private func createdNotes(on day: String, journal: NoteIdTitle?, entries: [NoteIdTitle]) -> [NoteIdTitle] {
        guard showsCreated else { return [] }
        var shown = Set(entries.map(\.noteId))
        if let journal { shown.insert(journal.noteId) }
        return (createdByDay[day] ?? []).filter { !shown.contains($0.noteId) && !$0.title.isEmpty }
    }

    /// The notes edited on `day`, without the ones already shown for that day (under All, a note made and changed
    /// the same day counts as created).
    private func editedNotes(on day: String, journal: NoteIdTitle?, entries: [NoteIdTitle]) -> [NoteIdTitle] {
        guard showsEdited else { return [] }
        var shown = Set(entries.map(\.noteId))
        if showsCreated { shown.formUnion((createdByDay[day] ?? []).map(\.noteId)) }
        if let journal { shown.insert(journal.noteId) }
        return (editedByDay[day] ?? []).filter { !shown.contains($0.noteId) && !$0.title.isEmpty }
    }

    // MARK: - Loading

    private var monthKey: String {
        String(format: "%04d-%02d", visibleMonth.year ?? 0, visibleMonth.month ?? 0)
    }

    /// The months the server is asked about: the one on screen, and in the Week view the months of that week.
    private var monthsToLoad: [String] {
        var months = [monthKey]
        if scope == .week, let interval = rangeInterval {
            for date in [interval.start, interval.end.addingTimeInterval(-1)] {
                let month = String(TodaysJournalNote.localISODay(date).prefix(7))
                if !months.contains(month) { months.append(month) }
            }
        }
        return months
    }

    private var rangeMonthsKey: String { monthsToLoad.joined(separator: ",") }

    /// Marks for the month on screen: cached journal days, and online the server's journal days (it knows days that
    /// aren't synced yet) and the notes created in that month.
    private func loadMonth() async {
        guard let profileId = appState.activeProfile?.id else { return }
        var days = PersistenceManager.shared.cachedDateNotes(serverProfileId: profileId)
        // The cache often lacks the `#dateNote` labels (and the journal's `#calendarRoot`), so online the server's
        // list counts.
        if let client = appState.client, appState.isOnline {
            let rootId = TodaysJournalNote.cachedJournalRootId(profileId: profileId) ?? ""
            for month in monthsToLoad {
                do {
                    var server = try await client.getDayNotesForMonth(month: month, calendarRootId: rootId)
                    // A cached root that isn't the journal's (moved, or another `#calendarRoot`) filters out every
                    // day: ask for all journals' days instead.
                    if server.isEmpty, !rootId.isEmpty {
                        server = try await client.getDayNotesForMonth(month: month, calendarRootId: "")
                    }
                    days.merge(server) { _, fromServer in fromServer }
                } catch {
                    Log.api.error("Calendar: notes-for-month \(month, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
                }
                for field in [NoteDateField.created, .modified] {
                    do {
                        let found = try await client.getNotesByDay(inMonth: month, field: field)
                        var merged = (field == .created ? createdByDay : editedByDay).filter { !$0.key.hasPrefix(month) }
                        merged.merge(found) { _, new in new }
                        if field == .created {
                            if merged != createdByDay { createdByDay = merged }
                        } else if merged != editedByDay {
                            editedByDay = merged
                        }
                    } catch {
                        Log.api.error("Calendar: notes by \(field.rawValue, privacy: .public) in \(month, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
                    }
                }
            }
        } else {
            // Offline the cache still knows when notes last changed (not when they were made).
            var edited = editedByDay
            for month in monthsToLoad {
                edited = edited.filter { !$0.key.hasPrefix(month) }
                for dayNumber in 1...31 {
                    let day = "\(month)-" + String(format: "%02d", dayNumber)
                    let notes = (try? PersistenceManager.shared.fetchCachedNotesEditedOnISODay(
                        dayISO: day, excludingNoteId: "", serverProfileId: profileId, limit: JournalDayEditedNotes.resultLimit
                    )) ?? []
                    if !notes.isEmpty { edited[day] = notes }
                }
            }
            if edited != editedByDay { editedByDay = edited }
        }
        if days != dayNotes { dayNotes = days }
        // A day just found on the server.
        if content.journal == nil, days[dayISO] != nil { await loadDay() }
    }

    private func loadDay() async {
        let day = dayISO
        guard let profileId = appState.activeProfile?.id else { return }
        let persistence = PersistenceManager.shared
        var result = DayContent(day: day)

        let journalId = dayNotes[day]
            ?? persistence.cachedNoteIds(withLabel: "dateNote", value: day, serverProfileId: profileId).first
        if let journalId {
            let cached = try? persistence.fetchCachedNote(id: journalId, serverProfileId: profileId)
            result.journal = NoteIdTitle(noteId: journalId, title: cached?.title ?? day, isProtected: cached?.isProtected ?? false)
            let children = (try? persistence.fetchCachedChildren(parentNoteId: journalId, serverProfileId: profileId)) ?? []
            result.entries = children.map { NoteIdTitle(noteId: $0.1.noteId, title: $0.1.title, isProtected: $0.1.isProtected) }
        }
        result.isLoaded = true

        // The day may have changed while this loaded.
        guard day == dayISO else { return }
        if result != content { content = result }
    }

    /// Made as Trilium's calendar makes it (online by the server, offline under the cached journal), then opened.
    private func createJournalNote() async {
        isCreating = true
        defer { isCreating = false }
        do {
            let note = try await TodaysJournalNote.find(appState: appState, now: selectedDate)
            dayNotes[dayISO] = note.noteId
            await loadDay()
            // A note just made opens ready to type, like new notes from the list and the tree.
            stack.push(.note(NoteDestination(noteId: note.noteId, title: note.title, startInEditMode: true)))
        } catch {
            errorTitle = String(localized: "Journal Note Not Created", comment: "Calendar: creating a day note failed")
            errorMessage = error.localizedDescription
        }
    }

    /// A new note under the day's journal note, opened ready to type like a new note from a list.
    private func createNote(in journal: NoteIdTitle) async {
        isCreating = true
        defer { isCreating = false }
        let model = TreeViewModel(appState: appState, parentNoteId: journal.noteId)
        let title = String(localized: "New note", comment: "Default title of a note created from a list")
        if let noteId = await model.createChildNote(parentNoteId: journal.noteId, title: title) {
            FreshEmptyNotes.register(noteId)
            stack.push(.note(NoteDestination(noteId: noteId, title: title, startInEditMode: true)))
            await loadDay()
        } else {
            errorTitle = String(localized: "Note Not Created", comment: "Calendar: making a note under the day's journal note failed")
            errorMessage = model.error ?? String(localized: "Could not create the note on the server.", comment: "Share import error")
        }
    }
}

/// The month grid: compact (rows of 40 pt; the system month view was too tall on a phone), with a dot under every
/// day that has a journal note. Arrows or a sideways swipe change the month.
struct JournalMonthCalendar: View {
    @Binding var selection: DateComponents
    @Binding var visibleMonth: DateComponents
    var markedDays: Set<String>

    @Environment(\.calendar) private var calendar
    private let rowHeight: CGFloat = 42

    private var monthStart: Date {
        calendar.date(from: DateComponents(year: visibleMonth.year, month: visibleMonth.month, day: 1)) ?? .now
    }

    /// Leading blanks, then the month's days.
    private var cells: [Int?] {
        let first = calendar.component(.weekday, from: monthStart)
        let leading = (first - calendar.firstWeekday + 7) % 7
        let days = calendar.range(of: .day, in: .month, for: monthStart)?.count ?? 30
        return Array(repeating: nil, count: leading) + (1...days).map { Optional($0) }
    }

    private var weekdaySymbols: [String] {
        // Two-letter names: one letter left two D's and two Z's in Dutch.
        let symbols = calendar.shortStandaloneWeekdaySymbols.map { String($0.prefix(2)).uppercased() }
        let start = calendar.firstWeekday - 1
        return Array(symbols[start...] + symbols[..<start])
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Text(monthStart, format: .dateTime.month(.wide).year())
                    .font(.headline)
                    .foregroundStyle(Color.trinoteTextPrimary)
                Spacer()
                Button { move(by: -1) } label: {
                    Image(systemName: "chevron.left").frame(width: 36, height: 32)
                }
                .accessibilityLabel(String(localized: "Previous Month", comment: "Calendar: show the month before"))
                Button { move(by: 1) } label: {
                    Image(systemName: "chevron.right").frame(width: 36, height: 32)
                }
                .accessibilityLabel(String(localized: "Next Month", comment: "Calendar: show the month after"))
            }
            .font(.body.weight(.semibold))
            .padding(.leading, 6)

            let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)
            LazyVGrid(columns: columns, spacing: 0) {
                ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                    Text(symbol)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.trinoteTextSecondary)
                        .frame(height: 22)
                }
                ForEach(Array(cells.enumerated()), id: \.offset) { _, day in
                    if let day { dayCell(day) } else { Color.clear.frame(height: rowHeight) }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 12)
        .contentShape(.rect)
        .gesture(
            DragGesture(minimumDistance: 30).onEnded { value in
                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                move(by: value.translation.width < 0 ? 1 : -1)
            }
        )
    }

    private func dayCell(_ day: Int) -> some View {
        let components = DateComponents(year: visibleMonth.year, month: visibleMonth.month, day: day)
        let isSelected = selection.year == components.year && selection.month == components.month && selection.day == day
        let date = calendar.date(from: components) ?? .now
        let isToday = calendar.isDateInToday(date)
        let isMarked = markedDays.contains(String(format: "%04d-%02d-%02d", components.year ?? 0, components.month ?? 0, day))
        return Button {
            selection = components
        } label: {
            ZStack {
                if isSelected {
                    Circle().fill(.tint).frame(width: 34, height: 34)
                } else if isToday {
                    Circle().strokeBorder(.tint, lineWidth: 1.5).frame(width: 34, height: 34)
                }
                Text("\(day)")
                    .font(.system(size: 16, weight: isSelected || isToday ? .semibold : .regular))
                    .foregroundStyle(isSelected ? AnyShapeStyle(Color.trinoteOnAccent) : isToday ? AnyShapeStyle(.tint) : AnyShapeStyle(Color.trinoteTextPrimary))
                    .monospacedDigit()
                Circle()
                    .fill(isSelected ? AnyShapeStyle(Color.trinoteOnAccent) : AnyShapeStyle(.tint))
                    .frame(width: 6, height: 6)
                    .offset(y: 13)
                    .opacity(isMarked ? 1 : 0)
            }
            .frame(maxWidth: .infinity, minHeight: rowHeight)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(date, format: .dateTime.weekday(.wide).day().month(.wide)))
        .accessibilityValue(isMarked ? String(localized: "Has a journal note", comment: "Calendar: VoiceOver value of a day with a journal note") : "")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func move(by months: Int) {
        guard let next = calendar.date(byAdding: .month, value: months, to: monthStart) else { return }
        withAnimation(.snappy(duration: 0.2)) {
            visibleMonth = calendar.dateComponents([.year, .month], from: next)
        }
    }
}
