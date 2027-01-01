import CoreGraphics
import Foundation

struct Journey: Codable, Identifiable, Hashable {
    struct Stop: Codable, Hashable { let name: String; let km: Double }
    struct Scene: Codable, Hashable { let fromKm: Double; let art: String; let name: String }
    struct Branch: Codable, Hashable { let journey: String; let km: Double }
    struct TrailMap: Codable, Hashable { let aspect: Double; let route: [[Double]]; let stopIndex: [Int] }

    let id: String
    let title: String
    let world: String
    let estimate: Bool
    let source: String
    let stops: [Stop]
    let scenes: [Scene]
    let branch: Branch?
    let map: TrailMap

    var totalKm: Double { stops.last?.km ?? 0 }

    func scene(at km: Double) -> Scene { scenes.last { $0.fromKm <= km } ?? scenes[0] }

    /// Number of stops reached, counting the starting point.
    func reached(at km: Double) -> Int { max(1, stops.filter { $0.km <= km }.count) }

    func nextStop(at km: Double) -> Stop? { stops.first { $0.km > km } }

    /// The part of the books each painting stands for. These are loose matches, to help choose your own pictures.
    static let resembles: [String: String] = [
        "hills": "The Shire",
        "heath": "Weathertop and the lonely lands east of Bree",
        "valley": "Rivendell",
        "snowpass": "The Misty Mountains",
        "gold": "Lothlórien",
        "gorge": "The Great River, or the forest river in Mirkwood",
        "marsh": "The Dead Marshes",
        "ashpass": "The Morgul Vale and Cirith Ungol",
        "volcano": "Mordor and Mount Doom",
        "lonepeak": "The Long Lake and the Lonely Mountain",
        "plains": "The plains of Rohan",
        "delta": "The Anduin between Pelargir and Minas Tirith",
        "dunes": "The open desert of Arrakis",
        "rocklands": "The Shield Wall and the rock country of Arrakis",
        "dunesnight": "The deep desert of Arrakis at night",
    ]

    /// Where a painting appears on this journey, in words. Empty if it is not used here.
    func uses(ofArt key: String) -> [String] {
        var lines: [String] = []
        let stretches = scenes.indices.filter { scenes[$0].art == key }.map { i in
            let end = i + 1 < scenes.count ? scenes[i + 1].fromKm : totalKm
            return "\(Int(scenes[i].fromKm.rounded()).formatted())–\(Int(end.rounded()).formatted()) km"
        }
        if !stretches.isEmpty { lines.append("Walk screen, " + stretches.joined(separator: " and ")) }
        let arrivals = stops.dropFirst().filter { scene(at: $0.km).art == key }.map(\.name)
        if !arrivals.isEmpty { lines.append("Arriving at " + arrivals.joined(separator: ", ")) }
        if scenes.last?.art == key { lines.append("Cover in the Journeys list") }
        return lines
    }

    /// Position along `map.route`, as a fractional index.
    func routePosition(at km: Double) -> Double {
        guard km > 0 else { return Double(map.stopIndex[0]) }
        guard km < totalKm else { return Double(map.stopIndex[stops.count - 1]) }
        let i = reached(at: km) - 1
        let share = (km - stops[i].km) / (stops[i + 1].km - stops[i].km)
        let a = Double(map.stopIndex[i]), b = Double(map.stopIndex[i + 1])
        return a + (b - a) * share
    }

    func point(atRoute position: Double) -> CGPoint {
        let i = min(max(Int(position), 0), map.route.count - 1), j = min(i + 1, map.route.count - 1)
        let f = position - Double(i), a = map.route[i], b = map.route[j]
        return CGPoint(x: a[0] + (b[0] - a[0]) * f, y: a[1] + (b[1] - a[1]) * f)
    }

    /// Roads that branch off this one.
    var roads: [Journey] { Journey.all.filter { $0.branch?.journey == id } }
    /// Roads that branch off at this distance.
    func roads(at km: Double) -> [Journey] { roads.filter { abs(($0.branch?.km ?? -100) - km) < 1 } }

    static let all: [Journey] = {
        guard let url = Bundle.main.url(forResource: "journeys", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let list = try? JSONDecoder().decode([Journey].self, from: data), !list.isEmpty
        else { fatalError("journeys.json is missing or unreadable") }
        return list
    }()

    static func with(id: String) -> Journey { all.first { $0.id == id } ?? all[0] }
}

struct DayTotal: Equatable {
    var date: Date
    var km: Double
    var steps: Double
}

struct Progress: Equatable {
    var days: [DayTotal] = []
    var km: Double { days.reduce(0) { $0 + $1.km } }
    var steps: Double { days.reduce(0) { $0 + $1.steps } }
    var bestDay: Double { days.map(\.km).max() ?? 0 }

    /// First day on which the running total reached `km`.
    func date(reaching km: Double) -> Date? {
        var sum = 0.0
        for day in days {
            sum += day.km
            if sum >= km { return day.date }
        }
        return nil
    }

    /// Joins lists that may share a day, which happens when you switch journeys mid-day.
    static func merging(_ lists: [[DayTotal]]) -> Progress {
        var byDay: [Date: DayTotal] = [:]
        for day in lists.joined() {
            var total = byDay[day.date] ?? DayTotal(date: day.date, km: 0, steps: 0)
            total.km += day.km
            total.steps += day.steps
            byDay[day.date] = total
        }
        return Progress(days: byDay.values.sorted { $0.date < $1.date })
    }
}

enum TrackingMode: String, Codable, CaseIterable, Identifiable {
    case all, one
    var id: String { rawValue }
    var title: String { self == .all ? "All journeys at once" : "One journey at a time" }
    var detail: String {
        self == .all ? "Every step counts on every journey." : "Steps count only on the journey you choose."
    }
}

/// Which journey was selected, and since when. Distance is always worked out from
/// Apple Health for these periods, so nothing is lost when the mode or start date changes.
struct Selection: Codable, Equatable {
    var journey: String
    var from: Date
}

enum Timeline {
    static func periods(for journey: String, selections: [Selection], start: Date, now: Date) -> [DateInterval] {
        selections.indices.compactMap { i in
            guard selections[i].journey == journey else { return nil }
            let from = i == 0 ? start : max(start, selections[i].from)
            let to = i + 1 < selections.count ? min(now, selections[i + 1].from) : now
            return from < to ? DateInterval(start: from, end: to) : nil
        }
    }
}
