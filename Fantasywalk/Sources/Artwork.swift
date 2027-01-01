import ImageIO
import Observation
import SwiftUI
import UIKit

/// Built-in paintings, plus any pictures you swap in. Your pictures stay in the app's own folder on this iPhone.
@MainActor @Observable
final class Artwork {
    /// One picture at the size it will be shown, in pixels.
    struct Request: Hashable {
        let key: String
        let width: Int
        let height: Int
        let revision: Int
    }

    private(set) var custom: Set<String> = []
    private var revisions: [String: Int] = [:]
    @ObservationIgnored private let cache = NSCache<NSString, UIImage>()
    @ObservationIgnored private let folder: URL

    init() {
        folder = URL.applicationSupportDirectory.appending(path: "Artwork", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        custom = Set(files.map { $0.deletingPathExtension().lastPathComponent })
        cache.totalCostLimit = 120_000_000
    }

    func request(_ key: String, pixels: CGSize) -> Request {
        Request(key: key, width: Int(pixels.width), height: Int(pixels.height), revision: revisions[key] ?? 0)
    }

    func revision(_ key: String) -> Int { revisions[key] ?? 0 }

    func cached(_ request: Request) -> UIImage? { cache.object(forKey: name(request)) }

    /// Reads and shrinks the picture away from the main thread, so scrolling and swiping stay smooth.
    func load(_ request: Request) async -> UIImage? {
        guard request.width > 0, request.height > 0 else { return nil }
        if let hit = cached(request) { return hit }
        let url = custom.contains(request.key) ? file(request.key) : Bundle.main.url(forResource: request.key, withExtension: "jpg")
        guard let url else { return nil }
        let size = CGSize(width: request.width, height: request.height)
        let image = await Task.detached(priority: .userInitiated) { Artwork.decode(url, filling: size) }.value
        if let image {
            cache.setObject(image, forKey: name(request), cost: Int(image.size.width * image.size.height) * 4)
        }
        return image
    }

    nonisolated private static func decode(_ url: URL, filling target: CGSize) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              var width = info[kCGImagePropertyPixelWidth] as? Double,
              var height = info[kCGImagePropertyPixelHeight] as? Double else { return nil }
        if let turn = info[kCGImagePropertyOrientation] as? Int, turn >= 5 { swap(&width, &height) }
        let scale = min(1, max(target.width / width, target.height / height))
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: Int((max(width, height) * scale).rounded(.up)),
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).map { UIImage(cgImage: $0) }
    }

    func replace(_ key: String, with data: Data) async -> Bool {
        guard let full = UIImage(data: data) else { return false }
        let scale = min(1, 2600 / max(full.size.width, full.size.height, 1))
        let size = CGSize(width: full.size.width * scale, height: full.size.height * scale)
        guard let small = await full.byPreparingThumbnail(ofSize: size),
              let jpeg = small.jpegData(compressionQuality: 0.88),
              (try? jpeg.write(to: file(key), options: .atomic)) != nil else { return false }
        custom.insert(key)
        revisions[key, default: 0] += 1
        return true
    }

    func restore(_ key: String) {
        try? FileManager.default.removeItem(at: file(key))
        custom.remove(key)
        revisions[key, default: 0] += 1
    }

    private func name(_ r: Request) -> NSString { "\(r.key)@\(r.width)x\(r.height)#\(r.revision)" as NSString }
    private func file(_ key: String) -> URL { folder.appending(path: key + ".jpg") }
}

/// A picture that fills its space without affecting layout.
struct ArtView: View {
    @Environment(Artwork.self) private var artwork
    @Environment(\.displayScale) private var displayScale
    let key: String
    var alignment: Alignment = .center
    /// Extra detail for pictures that are slowly zoomed.
    var zoom = 1.0
    @State private var image: UIImage?

    var body: some View {
        GeometryReader { geo in
            let scale = displayScale * zoom
            let request = artwork.request(key, pixels: CGSize(width: geo.size.width * scale, height: geo.size.height * scale))
            Color.night
                .overlay(alignment: alignment) {
                    if let shown = artwork.cached(request) ?? image { Image(uiImage: shown).resizable().scaledToFill() }
                }
                .clipped()
                .task(id: request) {
                    if let loaded = await artwork.load(request) { image = loaded }
                }
        }
        .accessibilityHidden(true)
    }
}
