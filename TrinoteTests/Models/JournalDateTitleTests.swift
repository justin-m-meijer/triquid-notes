import XCTest
@testable import Trinote

final class JournalDateTitleTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Amsterdam")!
        return calendar
    }

    private func now() -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: 27, hour: 15))!
    }

    func testDayNoteThisYearInDutch() {
        let text = JournalDateTitle.display(dateNote: "2026-11-27", monthNote: nil, yearNote: nil,
                                            now: now(), calendar: calendar, locale: Locale(identifier: "nl_NL"))
        XCTAssertEqual(text, "vrijdag 27 november")
    }

    func testDayNoteOtherYearCarriesTheYear() {
        let text = JournalDateTitle.display(dateNote: "2025-03-04", monthNote: nil, yearNote: nil,
                                            now: now(), calendar: calendar, locale: Locale(identifier: "nl_NL"))
        XCTAssertEqual(text, "dinsdag 4 maart 2025")
    }

    func testDayNoteInEnglish() {
        let text = JournalDateTitle.display(dateNote: "2026-11-27", monthNote: nil, yearNote: nil,
                                            now: now(), calendar: calendar, locale: Locale(identifier: "en_US"))
        XCTAssertEqual(text, "Friday, November 27")
    }

    func testMonthAndYearNotes() {
        let nl = Locale(identifier: "nl_NL")
        XCTAssertEqual(JournalDateTitle.display(dateNote: nil, monthNote: "2026-11", yearNote: nil,
                                                now: now(), calendar: calendar, locale: nl), "november 2026")
        XCTAssertEqual(JournalDateTitle.display(dateNote: nil, monthNote: nil, yearNote: "2026",
                                                now: now(), calendar: calendar, locale: nl), "2026")
    }

    func testUnreadableLabelsGiveNil() {
        let nl = Locale(identifier: "nl_NL")
        for bad in ["2026-W48", "2026-13-01", "2026-02-30", "27 - Friday", ""] {
            XCTAssertNil(JournalDateTitle.display(dateNote: bad, monthNote: nil, yearNote: nil,
                                                  now: now(), calendar: calendar, locale: nl), bad)
        }
        XCTAssertNil(JournalDateTitle.display(dateNote: nil, monthNote: "2026-Q4", yearNote: "26",
                                              now: now(), calendar: calendar, locale: nl))
    }
}
