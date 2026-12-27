import Observation
import SwiftUI
import UIKit

/// Built-in paintings, plus any pictures you swap in. Your pictures stay in the app's own folder on this iPhone.
@MainActor @Observable
final class Artwork {
    private(set) var custom: Set<String> = []
    @ObservationIgnored private let cache = NSCache<NSString, UIImage>()
    @ObservationIgnored private let folder: URL

    init() {
        folder = URL.applicationSupportDirectory.appending(path: "Artwork", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        custom = Set(files.map { $0.deletingPathExtension().lastPathComponent })
        cache.countLimit = 8
    }

    func image(_ key: String) -> UIImage {
        let isCustom = custom.contains(key)
        if let hit = cache.object(forKey: key as NSString) { return hit }
        let path = isCustom ? file(key).path : Bundle.main.path(forResource: key, ofType: "jpg") ?? ""
        let image = UIImage(contentsOfFile: path) ?? UIImage()
        cache.setObject(image, forKey: key as NSString)
        return image
    }

    func replace(_ key: String, with data: Data) async -> Bool {
        guard let full = UIImage(data: data) else { return false }
        let scale = min(1, 2600 / max(full.size.width, full.size.height, 1))
        let size = CGSize(width: full.size.width * scale, height: full.size.height * scale)
        guard let small = await full.byPreparingThumbnail(ofSize: size),
              let jpeg = small.jpegData(compressionQuality: 0.88),
              (try? jpeg.write(to: file(key), options: .atomic)) != nil else { return false }
        cache.removeObject(forKey: key as NSString)
        custom.remove(key)
        custom.insert(key)
        return true
    }

    func restore(_ key: String) {
        try? FileManager.default.removeItem(at: file(key))
        cache.removeObject(forKey: key as NSString)
        custom.remove(key)
    }

    private func file(_ key: String) -> URL { folder.appending(path: key + ".jpg") }
}

/// A picture that fills its space without affecting layout.
struct ArtView: View {
    @Environment(Artwork.self) private var artwork
    let key: String
    var alignment: Alignment = .center

    var body: some View {
        Color.clear
            .overlay(alignment: alignment) { Image(uiImage: artwork.image(key)).resizable().scaledToFill() }
            .clipped()
            .accessibilityHidden(true)
    }
}
