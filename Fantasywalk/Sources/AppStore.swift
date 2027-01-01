import Foundation
import Observation

enum MapStyle: String, Codable, CaseIterable, Identifiable {
    case painted, ink
    var id: String { rawValue }
    var title: String { self == .painted ? "Painted" : "Old ink" }
}

struct Arrival: Identifiable, Equatable {
    let journey: Journey
    let stopIndex: Int
    var id: String { "\(journey.id)-\(stopIndex)" }

    /// New arrivals, one per journey (its furthest stop), the current journey first.
    /// `seen` only goes up, so a moment of missing Health data cannot repeat a celebration.
    /// Pass `lowering` after the start date moves later, to forget stops without celebrating.
    static func news(km: [String: Double], seen: inout [String: Int], current: String, lowering: Bool) -> [Arrival] {
        var news: [Arrival] = []
        for journey in Journey.all {
            let reached = journey.reached(at: km[journey.id] ?? 0), before = seen[journey.id] ?? 1
            if lowering {
                seen[journey.id] = min(before, reached)
            } else if reached > before {
                seen[journey.id] = reached
                let arrival = Arrival(journey: journey, stopIndex: reached - 1)
                if journey.id == current { news.insert(arrival, at: 0) } else { news.append(arrival) }
            }
        }
        return news
    }
}

@MainActor @Observable
final class AppStore {
    struct Saved: Codable {
        var onboarded = false
        var mode = TrackingMode.all
        var start = Calendar.current.startOfDay(for: .now)
        var selections = [Selection(journey: "mountdoom", from: .now)]
        var mapStyle = MapStyle.painted
        var seen: [String: Int] = [:]
    }

    private static let key = "fantasywalk.saved"
    private static let focusKey = "fantasywalk.focus"
    private(set) var saved: Saved
    private(set) var progress: [String: Progress] = [:]
    private(set) var today = DayTotal(date: .now, km: 0, steps: 0)
    /// Average kilometres a day over the last 14 full days.
    private(set) var pace = 0.0
    private(set) var loaded = false
    private(set) var problem: String?
    var arrival: Arrival?
    private var waiting: [Arrival] = []
    private var lowerSeen = false
    /// The journey on screen in the Map tab, and in the Walk tab when all journeys are tracked.
    var focus: String {
        didSet { if demo == nil { UserDefaults.standard.set(focus, forKey: Self.focusKey) } }
    }

    private let health = Health()
    private var refreshing = false
    private var refreshAgain = false
    let demo: DemoData?

    init() {
        let demo = DemoData.fromLaunchArguments()
        self.demo = demo
        var state = Saved()
        if let demo {
            state = demo.saved
        } else if let data = UserDefaults.standard.data(forKey: Self.key) {
            if let old = try? JSONDecoder().decode(Saved.self, from: data) {
                state = old
            } else {
                UserDefaults.standard.set(data, forKey: Self.key + ".unreadable")   // kept, not overwritten
            }
        }
        saved = state
        let last = state.selections.last!.journey
        let viewed = demo == nil ? UserDefaults.standard.string(forKey: Self.focusKey) : nil
        focus = state.mode == .all ? viewed ?? last : last
        if demo == nil { save() }   // fixes the start date to the install day
    }

    var current: String { saved.selections.last!.journey }
    func progress(_ journey: Journey) -> Progress { progress[journey.id] ?? Progress() }

    func daysLeft(km: Double) -> Int? { pace > 0.05 ? Int((km / pace).rounded(.up)) : nil }

    // MARK: Settings

    func setMode(_ mode: TrackingMode) {
        change { $0.mode = mode }
        if mode == .one { focus = current }
    }
    func setStart(_ date: Date) {
        let day = Calendar.current.startOfDay(for: date)
        if saved.onboarded, day > saved.start { lowerSeen = true }
        change { $0.start = day }
    }
    func setMapStyle(_ style: MapStyle) { saved.mapStyle = style; save() }

    func select(_ journey: Journey) {
        focus = journey.id
        guard saved.onboarded else {   // still on the welcome screen: this is the first choice, not a switch
            saved.selections = [Selection(journey: journey.id, from: .now)]
            save()
            return
        }
        guard journey.id != current else { return }
        change { $0.selections.append(Selection(journey: journey.id, from: .now)) }
    }

    func finishOnboarding() async {
        do { try await health.requestAccess() } catch { problem = "Apple Health could not be opened. \(error.localizedDescription)" }
        saved.onboarded = true
        save()
        await refresh()
    }

    private func change(_ edit: (inout Saved) -> Void) {
        edit(&saved)
        save()
        Task { await refresh() }
    }

    private func save() {
        guard demo == nil, let data = try? JSONEncoder().encode(saved) else { return }
        UserDefaults.standard.set(data, forKey: Self.key)
    }

    // MARK: Progress

    func watch() async {
        await refresh()
        guard demo == nil else { return }
        for await _ in health.changes() { await refresh() }
    }

    func refresh() async {
        guard saved.onboarded else { return }
        if refreshing { refreshAgain = true; return }
        refreshing = true
        defer { refreshing = false }
        repeat {
            refreshAgain = false
            await load()
        } while refreshAgain
    }

    private func load() async {
        if let demo {
            progress = demo.progress; today = demo.today; pace = demo.pace; loaded = true
            return
        }
        let now = Date.now, cal = Calendar.current, midnight = cal.startOfDay(for: now)
        let state = saved, health = self.health
        let lowering = lowerSeen
        lowerSeen = false
        do {
            var fresh: [String: Progress] = [:]
            if state.mode == .all {
                let days = state.start < now ? try await health.days(in: DateInterval(start: state.start, end: now)) : []
                for journey in Journey.all { fresh[journey.id] = Progress(days: days) }
            } else {
                let periods = Journey.all.flatMap { journey in
                    Timeline.periods(for: journey.id, selections: state.selections, start: state.start, now: now).map { (journey.id, $0) }
                }
                // Asked all at once, so switching journeys often does not make this slower and slower.
                let lists = try await withThrowingTaskGroup(of: (String, [DayTotal]).self, returning: [String: [[DayTotal]]].self) { group in
                    for (id, period) in periods {
                        group.addTask { (id, try await health.days(in: period)) }
                    }
                    var lists: [String: [[DayTotal]]] = [:]
                    for try await (id, days) in group { lists[id, default: []].append(days) }
                    return lists
                }
                for journey in Journey.all { fresh[journey.id] = Progress.merging(lists[journey.id] ?? []) }
            }
            let recent = try await health.days(in: DateInterval(start: cal.date(byAdding: .day, value: -14, to: midnight)!, end: now))
            progress = fresh
            today = recent.first { $0.date == midnight } ?? DayTotal(date: midnight, km: 0, steps: 0)
            pace = recent.filter { $0.date < midnight }.reduce(0) { $0 + $1.km } / 14
            problem = nil
            loaded = true
            noteArrivals(lowering: lowering)
        } catch {
            lowerSeen = lowerSeen || lowering
            problem = "Apple Health could not be read just now. Your progress is safe and will update when it is available."
        }
    }

    private func noteArrivals(lowering: Bool) {
        var seen = saved.seen
        let news = Arrival.news(km: progress.mapValues(\.km), seen: &seen, current: current, lowering: lowering)
        saved.seen = seen
        save()
        for arrival in news {
            waiting.removeAll { $0.journey == arrival.journey }
            waiting.append(arrival)
        }
        showNextArrival()
    }

    /// Arrivals wait their turn, so none is lost when several happen at once.
    func showNextArrival() {
        if arrival == nil, !waiting.isEmpty { arrival = waiting.removeFirst() }
    }
}

extension AppStore.Saved {
    /// Anything missing or unreadable takes its default, so adding a setting never wipes the others.
    init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        onboarded = (try? c.decode(Bool.self, forKey: .onboarded)) ?? onboarded
        mode = (try? c.decode(TrackingMode.self, forKey: .mode)) ?? mode
        start = (try? c.decode(Date.self, forKey: .start)) ?? start
        if let list = try? c.decode([Selection].self, forKey: .selections), !list.isEmpty { selections = list }
        mapStyle = (try? c.decode(MapStyle.self, forKey: .mapStyle)) ?? mapStyle
        seen = (try? c.decode([String: Int].self, forKey: .seen)) ?? seen
    }
}

/// Sample data for simulator screenshots, for example: -demoKm 502 -demoTab map -demoInk YES
struct DemoData {
    let km: Double
    let pace = 6.1

    static func fromLaunchArguments() -> DemoData? {
        #if DEBUG
        let km = UserDefaults.standard.double(forKey: "demoKm")
        return km > 0 ? DemoData(km: km) : nil
        #else
        return nil
        #endif
    }

    var saved: AppStore.Saved {
        var s = AppStore.Saved()
        let d = UserDefaults.standard
        s.onboarded = !d.bool(forKey: "demoOnboarding")
        s.mode = d.bool(forKey: "demoOne") ? .one : .all
        s.mapStyle = d.bool(forKey: "demoInk") ? .ink : .painted
        s.selections = [Selection(journey: d.string(forKey: "demoJourney") ?? "mountdoom", from: .now)]
        return s
    }

    var today: DayTotal { DayTotal(date: Calendar.current.startOfDay(for: .now), km: 6.1, steps: 8412) }

    var progress: [String: Progress] {
        let count = max(1, Int(km / pace)), each = km / Double(count), cal = Calendar.current
        let days = (0..<count).map { i in
            DayTotal(date: cal.date(byAdding: .day, value: i - count + 1, to: today.date)!, km: each, steps: each * 1380)
        }
        return Dictionary(uniqueKeysWithValues: Journey.all.map { ($0.id, Progress(days: days)) })
    }
}
