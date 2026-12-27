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
    private(set) var saved: Saved
    private(set) var progress: [String: Progress] = [:]
    private(set) var today = DayTotal(date: .now, km: 0, steps: 0)
    /// Average kilometres a day over the last 14 full days.
    private(set) var pace = 0.0
    private(set) var loaded = false
    private(set) var problem: String?
    var arrival: Arrival?
    /// The journey on screen in the Walk and Map tabs.
    var focus: String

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
        } else if let data = UserDefaults.standard.data(forKey: Self.key),
                  let old = try? JSONDecoder().decode(Saved.self, from: data), !old.selections.isEmpty {
            state = old
        }
        saved = state
        focus = state.selections.last!.journey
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
    func setStart(_ date: Date) { change { $0.start = Calendar.current.startOfDay(for: date) } }
    func setMapStyle(_ style: MapStyle) { saved.mapStyle = style; save() }

    func select(_ journey: Journey) {
        focus = journey.id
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
        let state = saved
        do {
            var fresh: [String: Progress] = [:]
            if state.mode == .all {
                let days = state.start < now ? try await health.days(in: DateInterval(start: state.start, end: now)) : []
                for journey in Journey.all { fresh[journey.id] = Progress(days: days) }
            } else {
                for journey in Journey.all {
                    var lists: [[DayTotal]] = []
                    for period in Timeline.periods(for: journey.id, selections: state.selections, start: state.start, now: now) {
                        lists.append(try await health.days(in: period))
                    }
                    fresh[journey.id] = Progress.merging(lists)
                }
            }
            let recent = try await health.days(in: DateInterval(start: cal.date(byAdding: .day, value: -14, to: midnight)!, end: now))
            progress = fresh
            today = recent.first { $0.date == midnight } ?? DayTotal(date: midnight, km: 0, steps: 0)
            pace = recent.filter { $0.date < midnight }.reduce(0) { $0 + $1.km } / 14
            problem = nil
            loaded = true
            noteArrivals()
        } catch {
            problem = "Apple Health could not be read just now. Your progress is safe and will update when it is available."
        }
    }

    private func noteArrivals() {
        var news: Arrival?
        for journey in Journey.all {
            let reached = journey.reached(at: progress(journey).km), seen = saved.seen[journey.id] ?? 1
            if reached > seen, news == nil || journey.id == current { news = Arrival(journey: journey, stopIndex: reached - 1) }
            saved.seen[journey.id] = reached
        }
        save()
        if let news { arrival = news }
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
