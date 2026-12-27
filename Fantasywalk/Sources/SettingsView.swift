import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        NavigationStack {
            Form {
                TrackingOptions()
                Section("Map") {
                    Picker("Style", selection: Binding(get: { store.saved.mapStyle }, set: { store.setMapStyle($0) })) {
                        ForEach(MapStyle.allCases) { Text($0.title).tag($0) }
                    }
                }
                Section {
                    NavigationLink("Your artwork") { ArtworkView() }
                } footer: {
                    Text("Swap any painting or map for a picture of your own.")
                }
                Section("Distances") {
                    ForEach(Journey.all) { journey in
                        VStack(alignment: .leading, spacing: 3) {
                            Text("\(journey.title), \(journey.totalKm.km)").font(.subheadline.weight(.medium))
                            Text(journey.source).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.night.ignoresSafeArea())
            .navigationTitle("Settings")
        }
    }
}

struct TrackingOptions: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        Section {
            Picker("Tracking", selection: Binding(get: { store.saved.mode }, set: { store.setMode($0) })) {
                ForEach(TrackingMode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.inline).labelsHidden()
            if store.saved.mode == .one {
                Picker("Current journey", selection: Binding(get: { store.current }, set: { store.select(Journey.with(id: $0)) })) {
                    ForEach(Journey.all) { Text($0.title).tag($0.id) }
                }
                .pickerStyle(.navigationLink)
            }
        } header: {
            Text("Tracking")
        } footer: {
            Text(store.saved.mode == .all
                 ? "Every step counts on every journey."
                 : "Steps count only on the current journey. The others keep their distance until you return to them.")
        }
        Section {
            DatePicker("Start date", selection: Binding(get: { store.saved.start }, set: { store.setStart($0) }), in: ...Date.now, displayedComponents: .date)
        } footer: {
            Text("Pick an earlier day to count walks already in Apple Health.")
        }
    }
}

struct OnboardingView: View {
    @Environment(AppStore.self) private var store
    @State private var working = false

    var body: some View {
        ZStack {
            ArtView(key: "hills").ignoresSafeArea()
            LinearGradient(colors: [.black.opacity(0.6), .clear, .black.opacity(0.3)], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 10) {
                Text("Walk somewhere far away").font(.inscription(42, relativeTo: .largeTitle)).accessibilityAddTraits(.isHeader)
                Text("Your everyday steps carry you across Middle-earth and Dune.").font(.callout)
                Spacer()
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(TrackingMode.allCases) { mode in
                        Button { store.setMode(mode) } label: {
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: store.saved.mode == mode ? "checkmark.circle.fill" : "circle").foregroundStyle(Color.gold).font(.title3)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(mode.title).font(.headline)
                                    Text(mode.detail).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 0)
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(store.saved.mode == mode ? .isSelected : [])
                    }
                    Divider()
                    DatePicker("Start date", selection: Binding(get: { store.saved.start }, set: { store.setStart($0) }), in: ...Date.now, displayedComponents: .date)
                    Button {
                        working = true
                        Task { await store.finishOnboarding(); working = false }
                    } label: {
                        Text("Connect Apple Health").fontWeight(.semibold).foregroundStyle(Color.night).frame(maxWidth: .infinity).padding(.vertical, 8)
                    }
                    .buttonStyle(.glassProminent).disabled(working)
                }
                .padding(20)
                .glassEffect(.regular.tint(.black.opacity(0.35)), in: .rect(cornerRadius: 30))
            }
            .foregroundStyle(.white).padding(.horizontal, 20).padding(.vertical, 14)
        }
    }
}

struct ArtworkView: View {
    struct Slot: Identifiable, Hashable { let id: String; let name: String }
    @Environment(Artwork.self) private var artwork
    @State private var chosen: Slot?
    @State private var showPhotos = false
    @State private var showFiles = false
    @State private var photo: PhotosPickerItem?
    @State private var failed = false

    private let paintings: [Slot] = {
        var seen = Set<String>()
        return Journey.all.flatMap(\.scenes).filter { seen.insert($0.art).inserted }.map { Slot(id: $0.art, name: $0.name) }
    }()
    private let maps = Journey.all.flatMap { [Slot(id: "map_" + $0.id, name: $0.title), Slot(id: "ink_" + $0.id, name: $0.title + ", ink")] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Tap a picture to use your own. It stays on this iPhone.").font(.subheadline)
                Text("Paintings").font(.headline)
                grid(paintings)
                Text("Maps").font(.headline)
                Text("The trail is not drawn on your own maps.").font(.footnote).foregroundStyle(.secondary)
                grid(maps)
            }
            .padding(18)
        }
        .background(Color.night.ignoresSafeArea())
        .navigationTitle("Your artwork")
        .photosPicker(isPresented: $showPhotos, selection: $photo, matching: .images)
        .fileImporter(isPresented: $showFiles, allowedContentTypes: [.image]) { result in
            guard let url = try? result.get() else { return }
            let access = url.startAccessingSecurityScopedResource()
            let data = try? Data(contentsOf: url)
            if access { url.stopAccessingSecurityScopedResource() }
            use(data)
        }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            photo = nil
            Task { use(try? await item.loadTransferable(type: Data.self)) }
        }
        .alert("That picture could not be used", isPresented: $failed) { Button("OK") {} } message: { Text("Try a JPEG, PNG or HEIC picture.") }
    }

    private func grid(_ slots: [Slot]) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible())], spacing: 18) {
            ForEach(slots) { slot in
                Menu {
                    Button("Choose photo", systemImage: "photo") { chosen = slot; showPhotos = true }
                    Button("Choose file", systemImage: "folder") { chosen = slot; showFiles = true }
                    if artwork.custom.contains(slot.id) {
                        Button("Use the original", systemImage: "arrow.uturn.backward", role: .destructive) { artwork.restore(slot.id) }
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        ArtView(key: slot.id).frame(height: 180).clipShape(.rect(cornerRadius: 22))
                        Text(slot.name).font(.inscription(17, relativeTo: .body)).lineLimit(2).multilineTextAlignment(.leading)
                        if artwork.custom.contains(slot.id) { Text("Added by you").font(.footnote).foregroundStyle(Color.gold) }
                    }
                    .foregroundStyle(.white)
                }
            }
        }
    }

    private func use(_ data: Data?) {
        guard let slot = chosen else { return }
        Task {
            var ok = false
            if let data { ok = await artwork.replace(slot.id, with: data) }
            failed = !ok
        }
    }
}
