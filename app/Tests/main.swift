// Run with: app/build.sh test
import Foundation

func expect(_ ok: Bool, _ what: String) {
    print(ok ? "ok    \(what)" : "FAIL  \(what)")
    if !ok { exit(1) }
}

func response(date: String, place: Int = 685, count: Int) -> Data {
    Data("""
    {"StartDate":"\(date)","SelectedPlace":{"PlaceId":\(place),"Facilities":{"598":{"Name":"North","UnitTypes":{
      "1":{"Name":"Campsite","AvailableCount":\(count)},"2":{"Name":"Hook Up","AvailableCount":0}}}}}}
    """.utf8)
}

let day = Day.string(Date().addingTimeInterval(30 * 86400))
let watch = Watch(placeId: 685, parkName: "New Brighton SB", startDate: day, nights: 1)

expect(try ReserveCalifornia.parseAvailability(response(date: day, count: 3), for: watch) == .sites(["3 × Campsite, North"]),
       "lists only what's available")
expect(try ReserveCalifornia.parseAvailability(response(date: day, count: 0), for: watch) == .sites([]), "full park is empty")
expect((try? ReserveCalifornia.parseAvailability(response(date: "2020-01-01", count: 3), for: watch)) == nil,
       "rejects an answer for another date")
expect((try? ReserveCalifornia.parseAvailability(response(date: day, place: 1, count: 3), for: watch)) == nil,
       "rejects an answer for another park")
expect(!watch.isPast, "future date isn't past")
expect(Watch(placeId: 1, parkName: "", startDate: "2020-01-01", nights: 1).isPast, "old date is past")

let far = Watch(placeId: 685, parkName: "", startDate: "2027-06-26", nights: 1)
let clamped = Data("""
    {"StartDate":"2027-06-23","SelectedPlace":{"PlaceId":685,"Restrictions":{"FutureBookingEnds":"2027-06-23T00:00:00-07:00"},
     "Facilities":{"598":{"Name":"North","UnitTypes":{"1":{"Name":"Campsite","AvailableCount":3}}}}}}
    """.utf8)
expect(try ReserveCalifornia.parseAvailability(clamped, for: far, today: "2026-12-23") == .notBookableYet(opens: "2026-12-26"),
       "too far ahead: not bookable yet, with opening day")
expect(Day.bookingOpens(for: "2027-06-26", today: "2026-12-23", lastBookable: "2027-06-20") == nil,
       "no guess when the window isn't whole months")

expect(Email.isAppPassword("abcdefghijklmnop") && Email.isAppPassword("abcd efgh ijkl mnop "), "accepts an app password")
expect(!["hunter2", "Campsite-2027!xy", "abcdefghijklmno", "abcdefghijklmnopq", ""].contains(where: Email.isAppPassword),
       "refuses normal passwords")

let parks = try await ReserveCalifornia.parks()
expect(parks.contains { $0.id == 685 && $0.name == "New Brighton SB" }, "live: park list (\(parks.count) parks)")
let openings = try await ReserveCalifornia.availability(for: watch)
expect(true, "live: \(day) at New Brighton: \(openings)")
let nextYear = Watch(placeId: 685, parkName: "", startDate: Day.string(Date().addingTimeInterval(300 * 86400)), nights: 1)
let later = try await ReserveCalifornia.availability(for: nextYear)
if case .notBookableYet = later { expect(true, "live: \(nextYear.startDate) gives \(later)") }
else { expect(false, "live: far-off date should not be bookable, got \(later)") }
