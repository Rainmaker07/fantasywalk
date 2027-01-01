import XCTest
@testable import Fantasywalk

final class JourneyTests: XCTestCase {
    private let day: TimeInterval = 86_400
    private func at(_ n: Double) -> Date { Date(timeIntervalSince1970: n * day) }

    func testEveryJourneyIsComplete() {
        XCTAssertEqual(Journey.all.count, 6)
        for j in Journey.all {
            XCTAssertEqual(j.stops.first?.km, 0, j.id)
            XCTAssertEqual(j.stops.map(\.km), j.stops.map(\.km).sorted(), j.id)
            XCTAssertEqual(j.map.stopIndex.count, j.stops.count, j.id)
            XCTAssertLessThan(j.map.stopIndex.last!, j.map.route.count, j.id)
            if let b = j.branch { XCTAssertNotNil(Journey.all.first { $0.id == b.journey }, j.id) }
            for key in j.scenes.map(\.art) + ["map_" + j.id, "ink_" + j.id] {
                XCTAssertNotNil(Bundle.main.path(forResource: key, ofType: "jpg"), key)
            }
        }
        XCTAssertEqual(Journey.with(id: "mountdoom").totalKm, 2865)
    }

    func testPositionOnTheTrail() {
        let j = Journey.with(id: "mountdoom")
        XCTAssertEqual(j.reached(at: 0), 1)
        XCTAssertEqual(j.reached(at: 735), 5)
        XCTAssertEqual(j.nextStop(at: 502)?.name, "Rivendell")
        XCTAssertNil(j.nextStop(at: 9999))
        XCTAssertEqual(j.routePosition(at: 560), Double(j.map.stopIndex[3] + j.map.stopIndex[4]) / 2, accuracy: 0.001)
        XCTAssertEqual(j.routePosition(at: 9999), Double(j.map.stopIndex.last!))
        XCTAssertEqual(j.scene(at: 502).art, "heath")
    }

    func testEveryPaintingSaysWhereItIsUsed() {
        for key in Set(Journey.all.flatMap(\.scenes).map(\.art)) {
            XCTAssertFalse(Journey.all.flatMap { $0.uses(ofArt: key) }.isEmpty, key)
            XCTAssertNotNil(Journey.resembles[key], key)
        }
        let lines = Journey.with(id: "mountdoom").uses(ofArt: "volcano")
        XCTAssertEqual(lines.count, 3)
        XCTAssertEqual(lines[1], "Arriving at Cirith Ungol, Mount Doom")
        XCTAssertTrue(Journey.with(id: "carthag").uses(ofArt: "volcano").isEmpty)
    }

    func testSwitchingJourneysSplitsTheTime() {
        let picks = [Selection(journey: "a", from: at(5)), Selection(journey: "b", from: at(10)), Selection(journey: "a", from: at(12))]
        let a = Timeline.periods(for: "a", selections: picks, start: at(1), now: at(20))
        XCTAssertEqual(a, [DateInterval(start: at(1), end: at(10)), DateInterval(start: at(12), end: at(20))])
        XCTAssertEqual(Timeline.periods(for: "b", selections: picks, start: at(1), now: at(20)), [DateInterval(start: at(10), end: at(12))])
        XCTAssertEqual(Timeline.periods(for: "a", selections: picks, start: at(11), now: at(20)), [DateInterval(start: at(12), end: at(20))])
        XCTAssertTrue(Timeline.periods(for: "c", selections: picks, start: at(1), now: at(20)).isEmpty)
    }

    func testMergingSharedDays() {
        let p = Progress.merging([[DayTotal(date: at(1), km: 2, steps: 10)], [DayTotal(date: at(1), km: 3, steps: 5), DayTotal(date: at(2), km: 4, steps: 1)]])
        XCTAssertEqual(p.days.count, 2)
        XCTAssertEqual(p.km, 9)
        XCTAssertEqual(p.steps, 16)
        XCTAssertEqual(p.bestDay, 5)
        XCTAssertEqual(p.date(reaching: 6), at(2))
        XCTAssertNil(p.date(reaching: 10))
    }

    @MainActor func testArrivalsAreNeitherLostNorRepeated() {
        var seen: [String: Int] = [:]
        let km = ["mountdoom": 400.0, "carthag": 60.0]
        let first = Arrival.news(km: km, seen: &seen, current: "carthag", lowering: false)
        XCTAssertEqual(first.map(\.journey.id), ["carthag", "mountdoom"])
        XCTAssertEqual(first.map(\.stopIndex), [1, 3])
        XCTAssertTrue(Arrival.news(km: [:], seen: &seen, current: "carthag", lowering: false).isEmpty)
        XCTAssertTrue(Arrival.news(km: km, seen: &seen, current: "carthag", lowering: false).isEmpty)
        XCTAssertTrue(Arrival.news(km: [:], seen: &seen, current: "carthag", lowering: true).isEmpty)
        XCTAssertEqual(Arrival.news(km: km, seen: &seen, current: "carthag", lowering: false).count, 2)
    }

    @MainActor func testOlderSavedSettingsSurviveNewOnes() throws {
        let old = Data(#"{"onboarded":true,"mode":"one"}"#.utf8)
        let saved = try JSONDecoder().decode(AppStore.Saved.self, from: old)
        XCTAssertTrue(saved.onboarded)
        XCTAssertEqual(saved.mode, .one)
        XCTAssertEqual(saved.selections.first?.journey, "mountdoom")
    }

    func testStopsRunForwardAlongEveryMap() {
        for j in Journey.all {
            XCTAssertEqual(j.map.stopIndex, j.map.stopIndex.sorted(), j.id)
            XCTAssertEqual(Set(j.map.stopIndex).count, j.stops.count, j.id)
            XCTAssertEqual(j.map.stopIndex.last, j.map.route.count - 1, j.id)
        }
    }
}
