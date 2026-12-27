import SwiftUI

struct MapView: View {
    @Environment(AppStore.self) private var store
    @Environment(Artwork.self) private var artwork

    var body: some View {
        @Bindable var store = store
        let journey = Journey.with(id: store.focus), style = store.saved.mapStyle
        let key = (style == .ink ? "ink_" : "map_") + journey.id
        NavigationStack {
            Group {
                if artwork.custom.contains(key) {
                    OwnMap(image: artwork.image(key))
                } else {
                    TrailMapView(journey: journey, km: store.progress(journey).km, style: style, key: key).id(journey.id)
                }
            }
            .background((style == .ink ? Color(red: 0.55, green: 0.40, blue: 0.22) : Color.night).ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Picker("Journey", selection: $store.focus) {
                            ForEach(Journey.all) { Text($0.title).tag($0.id) }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Text(journey.title).lineLimit(1)
                            Image(systemName: "chevron.down")
                        }
                        .font(.subheadline.weight(.semibold))
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(style == .ink ? "Painted map" : "Old ink map", systemImage: style == .ink ? "paintpalette" : "scroll") {
                        withAnimation { store.setMapStyle(style == .ink ? .painted : .ink) }
                    }
                }
            }
        }
    }
}

struct TrailMapView: View {
    @Environment(Artwork.self) private var artwork
    let journey: Journey
    let km: Double
    let style: MapStyle
    let key: String

    var body: some View {
        GeometryReader { screen in
            let w = screen.size.width, h = w * journey.map.aspect, here = journey.routePosition(at: km)
            let spot = scaled(journey.point(atRoute: here), w, h)
            ScrollViewReader { proxy in
            ScrollView {
                ZStack(alignment: .topLeading) {
                    Image(uiImage: artwork.image(key)).resizable().frame(width: w, height: h).accessibilityHidden(true)
                    trail(from: 0, to: Double(journey.map.route.count - 1), w, h)
                        .stroke(style == .ink ? Color.ink : .white, style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [0.5, 8]))
                    trail(from: 0, to: here, w, h)
                        .stroke(style == .ink ? Color.marker : .gold, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                        .shadow(color: .black.opacity(style == .ink ? 0 : 0.5), radius: 2)
                    ForEach(journey.stops.indices, id: \.self) { stop($0, w, h) }
                    Circle().fill(Color.marker).stroke(.white, lineWidth: 3).frame(width: 20, height: 20)
                        .shadow(color: .black.opacity(0.5), radius: 4).position(spot).accessibilityLabel("You are here")
                }
                .frame(width: w, height: h)
                // An invisible marker in the layout at your position, for the map to scroll to.
                .background(alignment: .top) {
                    VStack(spacing: 0) {
                        Color.clear.frame(height: max(0, spot.y))
                        Color.clear.frame(height: 1).id("here")
                    }
                }
            }
            .scrollIndicators(.hidden)
            // Scrolling has to wait until the map has been laid out, or it is ignored.
            .task(id: km) {
                try? await Task.sleep(for: .milliseconds(150))
                proxy.scrollTo("here", anchor: UnitPoint(x: 0.5, y: 0.55))
            }
            }
        }
    }

    private func scaled(_ p: CGPoint, _ w: CGFloat, _ h: CGFloat) -> CGPoint { CGPoint(x: p.x * w, y: p.y * h) }

    private func trail(from a: Double, to b: Double, _ w: CGFloat, _ h: CGFloat) -> Path {
        Path { path in
            path.move(to: scaled(journey.point(atRoute: a), w, h))
            for i in stride(from: Int(a) + 1, through: Int(b), by: 1) { path.addLine(to: scaled(journey.point(atRoute: Double(i)), w, h)) }
            path.addLine(to: scaled(journey.point(atRoute: b), w, h))
        }
    }

    @ViewBuilder private func stop(_ i: Int, _ w: CGFloat, _ h: CGFloat) -> some View {
        let place = journey.stops[i], p = scaled(journey.point(atRoute: Double(journey.map.stopIndex[i])), w, h)
        let left = p.x < w / 2, room = (left ? p.x : w - p.x) - 20, done = place.km <= km
        Circle().fill(done ? (style == .ink ? Color.marker : .gold) : (style == .ink ? .paper : .white))
            .stroke(style == .ink ? Color.ink : .black.opacity(0.7), lineWidth: 2)
            .frame(width: 13, height: 13).position(p).accessibilityHidden(true)
        VStack(alignment: left ? .trailing : .leading, spacing: 0) {
            Text(place.name).font(.custom("Marcellus-Regular", fixedSize: 16)).lineLimit(1).minimumScaleFactor(0.7)
            Text(place.km.km).font(.system(size: 12, weight: .medium)).monospacedDigit()
        }
        .foregroundStyle(style == .ink ? Color.ink : .white)
        .padding(.horizontal, 9).padding(.vertical, 4)
        .background(style == .ink ? Color.paper.opacity(0.9) : .black.opacity(0.62), in: .rect(cornerRadius: 11))
        .frame(width: room, alignment: left ? .trailing : .leading)
        .position(x: left ? room / 2 + 6 : w - room / 2 - 6, y: p.y)
        .accessibilityElement(children: .combine)
        .accessibilityValue(done ? "Reached" : "Ahead")
    }
}

/// Your own map picture. The trail is not drawn on it, because its places are not known to the app.
struct OwnMap: View {
    let image: UIImage
    @State private var zoom = 1.0
    @GestureState private var pinch = 1.0

    var body: some View {
        GeometryReader { geo in
            let scale = min(max(zoom * pinch, 1), 6)
            ScrollView([.horizontal, .vertical]) {
                Image(uiImage: image).resizable().scaledToFit().frame(width: geo.size.width * scale)
                    .frame(minHeight: geo.size.height)
                    .accessibilityLabel("Your own map")
            }
            .scrollIndicators(.hidden)
            .simultaneousGesture(MagnifyGesture().updating($pinch) { v, s, _ in s = v.magnification }.onEnded { zoom = min(max(zoom * $0.magnification, 1), 6) })
        }
    }
}
