import SwiftUI
import ImageIO

/// Turns stored picture bytes into an image for the screen, scaled down to the size it's shown at.
/// The whole picture is always kept and shown; nothing is cropped.
enum Pictures {
    private static let cache = NSCache<NSString, CGImageBox>()

    final class CGImageBox {
        let image: CGImage
        init(_ image: CGImage) { self.image = image }
    }

    /// A picture already scaled for this size, if one was made before. A picture file never changes
    /// (a new picture gets a new file name), so a hit is always right.
    static func cached(_ file: String, maxPixel: Int) -> CGImage? {
        cache.object(forKey: "\(file)|\(maxPixel)" as NSString)?.image
    }

    static func image(from data: Data, maxPixel: Int, cacheKey: String?) -> CGImage? {
        let key = cacheKey.map { "\($0)|\(maxPixel)" as NSString }
        if let key, let hit = cache.object(forKey: key) { return hit.image }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        if let key { cache.setObject(CGImageBox(image), forKey: key) }
        return image
    }
}

/// A product's picture, loaded from the store. Shows a plain tile while there is no picture.
struct ProductPhoto: View {
    @EnvironmentObject private var store: Store
    let file: String?
    var maxPixel = 240

    @State private var image: CGImage?

    var body: some View {
        ZStack {
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFit()
            } else {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color.secondary.opacity(0.15))
                    .overlay(Image(systemName: "photo").foregroundStyle(.secondary))
            }
        }
        .task(id: "\(file ?? "")|\(store.fileTick)") { await load() }
    }

    private func load() async {
        guard let file else { image = nil; return }
        if let hit = Pictures.cached(file, maxPixel: maxPixel) { image = hit; return }
        guard let data = await store.photoData(file) else { return }
        let size = maxPixel
        let made = await Task.detached(priority: .userInitiated) {
            Pictures.image(from: data, maxPixel: size, cacheKey: file)
        }.value
        image = made
    }
}

/// Shows picture bytes that aren't saved yet (a photo just taken, or one the lookup brought).
struct DataPhoto: View {
    let data: Data
    var maxPixel = 1200

    var body: some View {
        if let image = Pictures.image(from: data, maxPixel: maxPixel, cacheKey: nil) {
            Image(decorative: image, scale: 1)
                .resizable()
                .scaledToFit()
        } else {
            Image(systemName: "photo").foregroundStyle(.secondary)
        }
    }
}
