import Foundation
import HealthKit

struct Health {
    private let store = HKHealthStore()
    private let distance = HKQuantityType(.distanceWalkingRunning)
    private let steps = HKQuantityType(.stepCount)
    /// Used only on days that have steps but no recorded distance.
    static let strideKm = 0.00072

    func requestAccess() async throws {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        try await store.requestAuthorization(toShare: [], read: [distance, steps])
    }

    /// Daily totals, with iPhone and Apple Watch overlaps already removed by Apple Health.
    func days(in period: DateInterval) async throws -> [DayTotal] {
        async let km = daily(distance, unit: .meterUnit(with: .kilo), in: period)
        async let count = daily(steps, unit: .count(), in: period)
        let (k, s) = try await (km, count)
        return Set(k.keys).union(s.keys).sorted().map { day in
            let walked = k[day] ?? 0, taken = s[day] ?? 0
            return DayTotal(date: day, km: walked > 0 ? walked : taken * Self.strideKm, steps: taken)
        }
    }

    private func daily(_ type: HKQuantityType, unit: HKUnit, in period: DateInterval) async throws -> [Date: Double] {
        let predicate = HKQuery.predicateForSamples(withStart: period.start, end: period.end, options: .strictStartDate)
        let query = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: type, predicate: predicate),
            options: .cumulativeSum,
            anchorDate: Calendar.current.startOfDay(for: period.start),
            intervalComponents: DateComponents(day: 1))
        var out: [Date: Double] = [:]
        for stat in try await query.result(for: store).statistics() {
            if let value = stat.sumQuantity()?.doubleValue(for: unit), value > 0 { out[stat.startDate] = value }
        }
        return out
    }

    /// Emits whenever Apple Health records new steps or walking distance while the app is open.
    func changes() -> AsyncStream<Void> {
        AsyncStream { continuation in
            guard HKHealthStore.isHealthDataAvailable() else { return continuation.finish() }
            let queries = [distance, steps].map { type in
                HKObserverQuery(sampleType: type, predicate: nil) { _, done, _ in
                    continuation.yield()
                    done()
                }
            }
            queries.forEach(store.execute)
            continuation.onTermination = { [store] _ in queries.forEach(store.stop) }
        }
    }
}
