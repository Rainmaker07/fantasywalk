import SwiftUI

struct JourneysView: View {
    @Environment(AppStore.self) private var store
    private let worlds = Journey.all.map(\.world).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    Text("Journeys").font(.inscription(40, relativeTo: .largeTitle)).accessibilityAddTraits(.isHeader)
                    Text(store.saved.mode.detail).font(.subheadline).foregroundStyle(.secondary)
                    ForEach(worlds, id: \.self) { world in
                        Text(world).font(.headline).padding(.top, 8)
                        ForEach(Journey.all.filter { $0.world == world }) { journey in
                            NavigationLink(value: journey) { JourneyCard(journey: journey) }.buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 18).padding(.bottom, 24)
            }
            .background(Color.night.ignoresSafeArea())
            .navigationDestination(for: Journey.self) { JourneyDetail(journey: $0) }
        }
    }
}

struct JourneyCard: View {
    @Environment(AppStore.self) private var store
    let journey: Journey

    var body: some View {
        let km = min(store.progress(journey).km, journey.totalKm)
        let selected = store.saved.mode == .one && store.current == journey.id
        ArtView(key: (journey.scenes.last ?? journey.scenes[0]).art)
            .frame(height: 172)
            .overlay { LinearGradient(colors: [.black.opacity(0.05), .black.opacity(0.8)], startPoint: .top, endPoint: .bottom) }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 7) {
                    Text(journey.title).font(.inscription(23)).multilineTextAlignment(.leading)
                    HStack {
                        Text(km > 0 ? "\(km.km) of \(length)" : length)
                        Spacer()
                        if selected { Label("Walking now", systemImage: "figure.walk").foregroundStyle(Color.gold) }
                    }
                    .font(.footnote.weight(.medium))
                    if km > 0 { TrailBar(value: km / journey.totalKm) }
                }
                .foregroundStyle(.white).padding(16)
            }
            .clipShape(.rect(cornerRadius: 28))
            .contentShape(.rect(cornerRadius: 28))
            .accessibilityElement(children: .combine)
    }

    private var length: String { (journey.estimate ? "about " : "") + journey.totalKm.km }
}

struct JourneyDetail: View {
    @Environment(AppStore.self) private var store
    let journey: Journey

    var body: some View {
        let progress = store.progress(journey), km = min(progress.km, journey.totalKm), reached = journey.reached(at: progress.km)
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                ArtView(key: journey.scene(at: km).art).frame(height: 330)
                    .overlay { LinearGradient(colors: [.clear, .night], startPoint: .center, endPoint: .bottom) }
                VStack(alignment: .leading, spacing: 18) {
                    Text(journey.title).font(.inscription(34, relativeTo: .largeTitle)).accessibilityAddTraits(.isHeader)
                    HStack(spacing: 12) {
                        Stat(value: km.km, label: "walked")
                        Stat(value: (journey.totalKm - km).km, label: "to go")
                        Stat(value: progress.bestDay.km, label: "best day")
                    }
                    if store.saved.mode == .one {
                        if store.current == journey.id {
                            Label("Your steps count here now", systemImage: "figure.walk").foregroundStyle(Color.gold)
                        } else {
                            Button { withAnimation { store.select(journey) } } label: {
                                Text("Walk this journey").fontWeight(.semibold).foregroundStyle(Color.night).frame(maxWidth: .infinity).padding(.vertical, 6)
                            }
                            .buttonStyle(.glassProminent)
                        }
                    } else if store.focus == journey.id {
                        Label("Showing on Walk and Map", systemImage: "checkmark").foregroundStyle(Color.gold)
                    } else {
                        Button { store.focus = journey.id } label: {
                            Text("Show on Walk and Map").fontWeight(.semibold).frame(maxWidth: .infinity).padding(.vertical, 6)
                        }
                        .buttonStyle(.glass)
                    }
                    if let branch = journey.branch {
                        road(Journey.with(id: branch.journey), "Branches off \(Journey.with(id: branch.journey).title) after \(branch.km.km)")
                    }
                    ForEach(journey.roads) { other in
                        road(other, "\(other.title) branches off after \((other.branch?.km ?? 0).km)")
                    }
                    VStack(spacing: 0) {
                        ForEach(journey.stops.indices, id: \.self) { i in
                            stopRow(i, reached: i < reached, date: i == 0 ? nil : progress.date(reaching: journey.stops[i].km))
                            if i < journey.stops.count - 1 { Divider().padding(.leading, 34) }
                        }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 6)
                    .background(.white.opacity(0.07), in: .rect(cornerRadius: 24))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(journey.estimate ? "Distance, an estimate" : "Distance").font(.footnote.weight(.semibold))
                        Text(journey.source).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 20)
            }
            .padding(.bottom, 24)
        }
        .ignoresSafeArea(edges: .top)
        .background(Color.night.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
    }

    private func road(_ other: Journey, _ text: String) -> some View {
        NavigationLink(value: other) {
            HStack {
                Label(text, systemImage: "arrow.triangle.branch").multilineTextAlignment(.leading)
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.secondary)
            }
            .font(.subheadline)
        }
        .buttonStyle(.plain)
    }

    private func stopRow(_ i: Int, reached: Bool, date: Date?) -> some View {
        HStack(spacing: 12) {
            Image(systemName: reached ? "checkmark.circle.fill" : "circle").foregroundStyle(reached ? Color.gold : .secondary).frame(width: 22)
                .accessibilityLabel(reached ? "Reached" : "Ahead")
            VStack(alignment: .leading, spacing: 1) {
                Text(journey.stops[i].name).font(.inscription(18, relativeTo: .body))
                if reached, let date { Text(date, format: .dateTime.day().month().year()).font(.footnote).foregroundStyle(.secondary) }
            }
            Spacer()
            Text(journey.stops[i].km.km).font(.subheadline).monospacedDigit()
        }
        .padding(.vertical, 11)
        .accessibilityElement(children: .combine)
    }
}
