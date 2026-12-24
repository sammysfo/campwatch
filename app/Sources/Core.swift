import Foundation

/// One thing to look for: a park, an arrival date, and a number of nights.
struct Watch: Codable, Identifiable, Equatable {
    var id = UUID()
    var placeId: Int
    var parkName: String
    var startDate: String  // yyyy-MM-dd
    var nights: Int

    // Whether we've already told the user about the current opening.
    var notified = false
    var emailed = false

    var bookingURL: URL { URL(string: "https://reservecalifornia.com/park/\(placeId)")! }
    var isPast: Bool { startDate < Day.todayInCalifornia() }
    var summary: String { "\(Day.pretty(startDate)), \(nights) night\(nights == 1 ? "" : "s")" }
}

struct Park: Identifiable, Hashable {
    let id: Int
    let name: String
}

enum Availability: Equatable {
    /// One line per type of site that's available; empty if nothing is.
    case sites([String])
    /// Too far ahead to book. `opens` is our estimate of the first day it can be booked.
    case notBookableYet(opens: String?)
}

struct CampError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

enum Day {
    private static func formatter(_ zone: TimeZone) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = zone
        f.dateFormat = "yyyy-MM-dd"
        return f
    }

    static func string(_ date: Date) -> String { formatter(.current).string(from: date) }

    static func todayInCalifornia() -> String {
        formatter(TimeZone(identifier: "America/Los_Angeles")!).string(from: Date())
    }

    /// Parks take bookings a set number of months ahead. If `lastBookable` is a whole number of
    /// months after `today`, `day` should become bookable that many months before it.
    static func bookingOpens(for day: String, today: String, lastBookable: String) -> String? {
        let f = formatter(TimeZone(identifier: "UTC")!)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = f.timeZone
        guard let day = f.date(from: day), let now = f.date(from: today), let last = f.date(from: lastBookable),
              let months = calendar.dateComponents([.month], from: now, to: last).month, months > 0,
              calendar.date(byAdding: .month, value: months, to: now) == last,
              let opens = calendar.date(byAdding: .month, value: -months, to: day)
        else { return nil }
        return f.string(from: opens)
    }

    static func pretty(_ day: String) -> String {
        guard let date = formatter(.current).date(from: day) else { return day }
        return date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().year())
    }
}

/// The undocumented backend that reservecalifornia.com itself uses.
enum ReserveCalifornia {
    private static let base =
        "https://california-rdr.prod.cali.rd12.recreation-management.tylerapp.com/rdr/"

    private static func request(_ path: String, body: [String: Any]? = nil) async throws -> Data {
        var req = URLRequest(url: URL(string: base + path)!, timeoutInterval: 60)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.setValue("application/json", forHTTPHeaderField: "accept")
        req.setValue("https://reservecalifornia.com", forHTTPHeaderField: "origin")
        req.setValue("https://reservecalifornia.com/", forHTTPHeaderField: "referer")
        req.setValue("cali", forHTTPHeaderField: "tenantid")
        req.setValue("campwatch/3.0", forHTTPHeaderField: "user-agent")
        if let body {
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "content-type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            throw CampError("Reserve California returned an error (\(status))")
        }
        return data
    }

    static func parks() async throws -> [Park] {
        try parseParks(await request("fd/citypark"))
    }

    static func availability(for watch: Watch) async throws -> Availability {
        let data = try await request("search/place", body: [
            "PlaceId": watch.placeId,
            "StartDate": watch.startDate,
            "Nights": String(watch.nights),
        ])
        return try parseAvailability(data, for: watch)
    }

    static func parseParks(_ data: Data) throws -> [Park] {
        struct Entry: Decodable {
            let Name: String?
            let IsActive: Bool?
            let EntityType: String?
            let PlaceId: Int?
        }
        var names: [Int: String] = [:]
        for e in try JSONDecoder().decode([String: Entry].self, from: data).values {
            if e.EntityType == "Park", e.IsActive == true, let id = e.PlaceId, id > 0, let name = e.Name {
                names[id] = name.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return names.map { Park(id: $0.key, name: $0.value) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func parseAvailability(
        _ data: Data, for watch: Watch, today: String = Day.todayInCalifornia()
    ) throws -> Availability {
        struct Response: Decodable {
            let StartDate: String?
            let SelectedPlace: Place?
        }
        struct Place: Decodable {
            let PlaceId: Int
            let Facilities: [String: Facility]?
            let Restrictions: Restrictions?
        }
        struct Restrictions: Decodable {
            let FutureBookingEnds: String?
        }
        struct Facility: Decodable {
            let Name: String?
            let UnitTypes: [String: UnitType]?
        }
        struct UnitType: Decodable {
            let Name: String?
            let AvailableCount: Int?
        }

        let response = try JSONDecoder().decode(Response.self, from: data)
        guard let place = response.SelectedPlace, place.PlaceId == watch.placeId else {
            throw CampError("Reserve California didn't return this park")
        }
        // Asked about a date outside the booking window, the API silently answers for the nearest
        // date inside it: today for past dates, the last bookable day for ones too far ahead.
        if let last = (place.Restrictions?.FutureBookingEnds?.prefix(10)).map(String.init), last < watch.startDate {
            return .notBookableYet(
                opens: Day.bookingOpens(for: watch.startDate, today: today, lastBookable: last))
        }
        guard response.StartDate?.prefix(10) == watch.startDate[...] else {
            throw CampError("Reserve California answered for a different date")
        }
        return .sites((place.Facilities ?? [:]).values.flatMap { facility in
            (facility.UnitTypes ?? [:]).values.compactMap { unit -> String? in
                guard let count = unit.AvailableCount, count > 0 else { return nil }
                return "\(count) × \(unit.Name ?? "Site"), \(facility.Name ?? "Campground")"
            }
        }.sorted())
    }
}
