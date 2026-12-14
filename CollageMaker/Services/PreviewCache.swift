import Foundation
import CoreGraphics

nonisolated struct PreviewKey: Hashable, Sendable {
    static let thumbnail = 600
    static let editor = 1600

    let id: UUID
    let rotation: Int
    let effects: ImageAdjustment
    let autoRotate: Bool
    var limit: Int

    init(_ item: ImageItem, autoRotate: Bool, limit: Int) {
        id = item.id
        rotation = item.crop.rotation
        effects = item.adjustment
        self.autoRotate = autoRotate
        self.limit = limit
    }
}

// NSCache synchronizes lookups and inserts. Keep decoding off the UI thread,
// with a separate queue so a long list of thumbnails cannot block the editor.
nonisolated private final class PreviewStore: @unchecked Sendable {
    private final class Key: NSObject {
        let value: PreviewKey
        init(_ value: PreviewKey) { self.value = value }
        override var hash: Int { value.hashValue }
        override func isEqual(_ object: Any?) -> Bool { (object as? Key)?.value == value }
    }

    private let images = NSCache<Key, CGImage>()

    init(megabytes: Int) { images.totalCostLimit = megabytes * 1024 * 1024 }

    subscript(key: PreviewKey) -> CGImage? { images.object(forKey: Key(key)) }

    func insert(_ image: CGImage, for key: PreviewKey) {
        images.setObject(image, forKey: Key(key), cost: image.bytesPerRow * image.height)
    }
}

actor PreviewCache {
    static let shared = PreviewCache(megabytes: 48)
    static let editor = PreviewCache(megabytes: 80)
    private let store: PreviewStore

    init(megabytes: Int) { store = PreviewStore(megabytes: megabytes) }

    nonisolated static func cache(for key: PreviewKey) -> PreviewCache {
        key.limit > PreviewKey.thumbnail ? editor : shared
    }

    nonisolated func cached(_ key: PreviewKey) -> CGImage? { store[key] }

    nonisolated static func placeholder(for key: PreviewKey) -> CGImage? {
        guard key.limit > PreviewKey.thumbnail else { return nil }
        var small = key
        small.limit = PreviewKey.thumbnail
        return shared.cached(small)
    }

    func image(_ item: ImageItem, key: PreviewKey) -> CGImage? {
        guard !Task.isCancelled else { return nil }
        if let result = cached(key) { return result }
        guard let image = CollageEngine.process(item, autoRotate: key.autoRotate, limit: key.limit) else { return nil }
        store.insert(image, for: key)
        return image
    }
}
