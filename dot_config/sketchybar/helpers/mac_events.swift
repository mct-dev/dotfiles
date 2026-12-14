// Read-only EventKit fallback for Macs without a Google Calendar login in gog.
import EventKit
import Foundation

struct CalendarRow: Encodable {
    let id: String
    let name: String
    let selected: Bool
}

struct EventRow: Encodable {
    let id: String
    let title: String
    let start: TimeInterval
    let url: String
    let video = false
}

struct Agenda: Encodable {
    var calendars: [CalendarRow] = []
    var events: [EventRow] = []
}

let store = EKEventStore()
let args = CommandLine.arguments
let status = EKEventStore.authorizationStatus(for: .event)
if status == .notDetermined && args.contains("--request") {
    _ = try await store.requestFullAccessToEvents()
}
let authorization = EKEventStore.authorizationStatus(for: .event)
guard authorization == .fullAccess else {
    exit(authorization == .notDetermined ? 2 : 3)
}

let chosen = try JSONDecoder().decode([String]?.self, from: Data(args[1].utf8))
let available = store.calendars(for: .event)
var result = Agenda()
let calendars = available.filter { calendar in
    let id = calendar.calendarIdentifier
    let name = "\(calendar.title) · \(calendar.source.title)"
    let enabled = calendar.type != .birthday && calendar.type != .subscription
    result.calendars.append(CalendarRow(id: id, name: name, selected: enabled))
    return chosen?.contains(id) ?? enabled
}

if !calendars.isEmpty {
    let now = Date()
    let end = Calendar.current.date(byAdding: .day, value: Int(args[2])!, to: now)!
    let query = store.predicateForEvents(withStart: now, end: end, calendars: calendars)
    for event in store.events(matching: query) {
        guard !event.isAllDay, event.startDate > now, event.status != .canceled else { continue }
        if event.attendees?.contains(where: { $0.isCurrentUser && $0.participantStatus == .declined }) == true {
            continue
        }
        let link = event.url?.scheme == "https" ? event.url!.absoluteString : ""
        result.events.append(EventRow(id: event.calendar.calendarIdentifier, title: event.title ?? "",
                                    start: event.startDate.timeIntervalSince1970, url: link))
    }
}
FileHandle.standardOutput.write(try JSONEncoder().encode(result))
