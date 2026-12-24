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

expect(try ReserveCalifornia.parseOpenings(response(date: day, count: 3), for: watch) == ["3 × Campsite, North"],
       "lists only what's available")
expect(try ReserveCalifornia.parseOpenings(response(date: day, count: 0), for: watch).isEmpty, "full park is empty")
expect((try? ReserveCalifornia.parseOpenings(response(date: "2020-01-01", count: 3), for: watch)) == nil,
       "rejects an answer for another date")
expect((try? ReserveCalifornia.parseOpenings(response(date: day, place: 1, count: 3), for: watch)) == nil,
       "rejects an answer for another park")
expect(!watch.isPast, "future date isn't past")
expect(Watch(placeId: 1, parkName: "", startDate: "2020-01-01", nights: 1).isPast, "old date is past")

let parks = try await ReserveCalifornia.parks()
expect(parks.contains { $0.id == 685 && $0.name == "New Brighton SB" }, "live: park list (\(parks.count) parks)")
let openings = try await ReserveCalifornia.openings(for: watch)
expect(true, "live: \(day) at New Brighton: \(openings)")
