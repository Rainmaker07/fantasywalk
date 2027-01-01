import SwiftUI

struct ArrivalView: View {
    @Environment(AppStore.self) private var store
    @Environment(Artwork.self) private var artwork
    @Environment(\.dismiss) private var dismiss
    @State private var postcard: Image?
    let arrival: Arrival

    private var journey: Journey { arrival.journey }
    private var stop: Journey.Stop { journey.stops[arrival.stopIndex] }
    private var next: Journey.Stop? { arrival.stopIndex + 1 < journey.stops.count ? journey.stops[arrival.stopIndex + 1] : nil }

    var body: some View {
        let progress = store.progress(journey), art = journey.scene(at: stop.km).art
        ZStack {
            ArtView(key: art).ignoresSafeArea()
            LinearGradient(colors: [.black.opacity(0.65), .clear, .black.opacity(0.4)], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            VStack(spacing: 8) {
                Text("You have arrived").font(.callout.weight(.medium))
                Text(stop.name).font(.inscription(52, relativeTo: .largeTitle)).multilineTextAlignment(.center).minimumScaleFactor(0.6)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                VStack(alignment: .leading, spacing: 16) {
                    Text(summary(progress)).font(.body)
                    HStack(spacing: 12) {
                        Stat(value: progress.steps.formatted(.number.notation(.compactName)), label: "steps")
                        Stat(value: progress.bestDay.km, label: "best day")
                        if let next { Stat(value: next.name, label: "next, \((next.km - stop.km).km)") }
                    }
                    ForEach(journey.roads(at: stop.km)) { road in
                        Button {
                            if store.saved.mode == .one { store.select(road) } else { store.focus = road.id }
                            dismiss()
                        } label: {
                            Label("A road branches here: \(road.title)", systemImage: "arrow.triangle.branch")
                                .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 4)
                        }
                        .buttonStyle(.glass)
                    }
                    HStack(spacing: 10) {
                        Button { dismiss() } label: {
                            Text(next == nil ? "Done" : "Walk on").fontWeight(.semibold).foregroundStyle(Color.night).frame(maxWidth: .infinity).padding(.vertical, 6)
                        }
                        .buttonStyle(.glassProminent)
                        if let postcard {
                            ShareLink(item: postcard, preview: SharePreview(stop.name, image: postcard)) {
                                Text("Postcard").fontWeight(.semibold).frame(maxWidth: .infinity).padding(.vertical, 6)
                            }
                            .buttonStyle(.glass)
                        }
                    }
                }
                .padding(22)
                .glassEffect(.regular.tint(.black.opacity(0.28)), in: .rect(cornerRadius: 32))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 18).padding(.top, 20).padding(.bottom, 12)
        }
        .sensoryFeedback(.success, trigger: postcard != nil)
        .task {
            // Drawn once the screen has finished appearing, so the animation stays smooth.
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled,
                  let picture = await artwork.load(artwork.request(art, pixels: CGSize(width: 1080, height: 1350))) else { return }
            let renderer = ImageRenderer(content: Postcard(image: picture, place: stop.name, detail: "\(stop.km.km) on foot"))
            renderer.scale = 3
            postcard = renderer.uiImage.map { Image(uiImage: $0) }
        }
    }

    private func summary(_ progress: Progress) -> String {
        guard arrival.stopIndex > 0, let end = progress.date(reaching: stop.km),
              let start = progress.date(reaching: max(0.001, journey.stops[arrival.stopIndex - 1].km)) else { return "\(stop.km.km) on foot." }
        let days = (Calendar.current.dateComponents([.day], from: start, to: end).day ?? 0) + 1
        return "\(stop.km.km) on foot. The road from \(journey.stops[arrival.stopIndex - 1].name) took you \(days == 1 ? "a day" : "\(days) days")."
    }
}

struct Postcard: View {
    let image: UIImage
    let place: String
    let detail: String

    var body: some View {
        Image(uiImage: image).resizable().scaledToFill().frame(width: 360, height: 450).clipped()
            .overlay { LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .center, endPoint: .bottom) }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(place).font(.custom("Marcellus-Regular", fixedSize: 38))
                    Text(detail).font(.system(size: 15, weight: .medium))
                }
                .foregroundStyle(.white).padding(22)
            }
            .padding(12).background(Color.paper)
    }
}
