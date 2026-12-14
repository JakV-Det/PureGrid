import SwiftUI

struct PreviewImage: View {
    let item: ImageItem
    let autoRotate: Bool
    let limit: Int
    var interpolation: Image.Interpolation = .medium
    var body: some View {
        let key = PreviewKey(item, autoRotate: autoRotate, limit: limit)
        GeometryReader { proxy in
            CachedPreview(item: item, key: key) { image in
                FastCroppedImageView(cgImage: image, targetSize: proxy.size, offset: item.crop, interpolation: interpolation)
            }
        }
    }
}

struct CachedPreview<Content: View>: View {
    let item: ImageItem
    let key: PreviewKey
    @ViewBuilder let content: (CGImage) -> Content

    // Keep the visible bitmap alive even if NSCache evicts it under memory pressure.
    @State private var loaded: (key: PreviewKey, image: CGImage?)?

    var body: some View {
        let cache = PreviewCache.cache(for: key)
        let ready = loaded?.key == key
        let image = ready ? loaded?.image : cache.cached(key) ?? PreviewCache.placeholder(for: key)
        Group {
            if let image {
                content(image)
            } else if ready {
                Image(systemName: "exclamationmark.triangle").help("Bild konnte nicht geladen werden")
            } else if let loaded, loaded.key.id == key.id, let previous = loaded.image {
                content(previous)
            } else {
                Color.secondary.opacity(0.1)
            }
        }
        .task(id: key) {
            guard loaded?.key != key else { return }
            let result: CGImage?
            if let hit = cache.cached(key) {
                result = hit
            } else {
                result = await cache.image(item, key: key)
            }
            guard !Task.isCancelled else { return }
            loaded = (key, result)
        }
    }
}

struct FastCroppedImageView: View {
    let cgImage: CGImage
    let targetSize: CGSize
    let offset: CropOffset
    var interpolation: Image.Interpolation = .high

    var body: some View {
        let rect = CollageEngine.placement(cgImage, in: CGRect(origin: .zero, size: targetSize), crop: offset)
        Image(decorative: cgImage, scale: 1)
            .resizable()
            .interpolation(interpolation)
            .frame(width: rect.width, height: rect.height)
            .position(x: rect.midX, y: targetSize.height - rect.midY)
            .frame(width: targetSize.width, height: targetSize.height)
            .clipped()
    }
}
