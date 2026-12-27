import SwiftUI

struct WalkView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drift = false

    private var focused: Journey { Journey.with(id: store.focus) }

    var body: some View {
        @Bindable var store = store
        let art = focused.scene(at: store.progress(focused).km).art
        ZStack {
            ArtView(key: art)
                .scaleEffect(drift ? 1.09 : 1)
                .id(art)
                .transition(.opacity)
                .ignoresSafeArea()
            LinearGradient(stops: [
                .init(color: .black.opacity(0.62), location: 0), .init(color: .black.opacity(0.38), location: 0.24),
                .init(color: .clear, location: 0.44), .init(color: .clear, location: 0.6), .init(color: .black.opacity(0.45), location: 1),
            ], startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()

            if store.saved.mode == .all {
                TabView(selection: $store.focus) {
                    ForEach(Journey.all) { WalkPage(journey: $0).padding(.bottom, 34).tag($0.id) }
                }
                .tabViewStyle(.page(indexDisplayMode: .always))
            } else {
                WalkPage(journey: focused).padding(.bottom, 12)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.6), value: art)
        .onAppear {
            guard !reduceMotion, store.demo == nil else { return }
            withAnimation(.easeInOut(duration: 24).repeatForever(autoreverses: true)) { drift = true }
        }
    }
}

struct WalkPage: View {
    @Environment(AppStore.self) private var store
    let journey: Journey

    var body: some View {
        let progress = store.progress(journey), km = min(progress.km, journey.totalKm)
        let last = journey.stops[journey.reached(at: km) - 1], next = journey.nextStop(at: km)
        VStack(alignment: .leading, spacing: 6) {
            Text(journey.title).font(.subheadline.weight(.medium))
            Text(heading(km: km, last: last, next: next)).font(.inscription(40, relativeTo: .largeTitle)).lineLimit(3).minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
            if let next { Text(ahead(next, km)).font(.callout) }
            Spacer(minLength: 24)
            card(progress: progress, km: km, last: last, next: next)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func heading(km: Double, last: Journey.Stop, next: Journey.Stop?) -> String {
        guard let next else { return "You made it to \(last.name)" }
        if last.km > 0 { return "\(last.name) is behind you" }
        return km < 1 ? "Setting out from \(last.name)" : "On the way to \(next.name)"
    }

    private func ahead(_ next: Journey.Stop, _ km: Double) -> String {
        let left = next.km - km, text = "\(left.km) to \(next.name)"
        guard let days = store.daysLeft(km: left) else { return text }
        return text + (days == 1 ? ", about a day away" : ", about \(days) days away")
    }

    private func card(progress: Progress, km: Double, last: Journey.Stop, next: Journey.Stop?) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text(store.today.km.km).font(.system(size: 38, weight: .semibold)).monospacedDigit()
                Spacer()
                Text("walked today").font(.subheadline)
            }
            .accessibilityElement(children: .combine)
            if let next {
                TrailBar(value: (km - last.km) / (next.km - last.km))
                HStack {
                    Text("\(last.name), \(last.km.km)")
                    Spacer()
                    Text("\(next.name), \(next.km.km)")
                }
                .font(.footnote).lineLimit(1).minimumScaleFactor(0.7)
            } else {
                TrailBar(value: 1)
            }
            HStack(spacing: 12) {
                Stat(value: store.today.steps.formatted(.number.precision(.fractionLength(0))), label: "steps today")
                Stat(value: km.km, label: "on this road")
                Stat(value: (km / journey.totalKm).formatted(.percent.precision(.fractionLength(1))), label: "complete")
            }
            if let note { Text(note).font(.footnote).foregroundStyle(.white.opacity(0.9)) }
        }
        .padding(20)
        .glassEffect(.regular.tint(.black.opacity(0.28)), in: .rect(cornerRadius: 30))
    }

    private var note: String? {
        if let problem = store.problem { return problem }
        if store.loaded, store.demo == nil, store.today.steps == 0, store.pace == 0 {
            return "No steps found yet. If you have been walking, open the Health app, tap your picture, then Apps, and allow Fantasywalk to read steps and distance."
        }
        return nil
    }
}
