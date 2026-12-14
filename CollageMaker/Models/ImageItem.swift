import Foundation
import ImageIO

nonisolated struct ImageItem: Identifiable, Codable, Sendable {
    let id: UUID
    let data: Data
    let filename: String
    var crop = CropOffset.center
    var adjustment = ImageAdjustment.standard

    init(data: Data, filename: String) {
        id = UUID()
        self.data = data
        self.filename = filename
    }

    var original: Self {
        var copy = self
        copy.crop = .center
        copy.adjustment = .standard
        return copy
    }

    func decode(limit: Int? = nil) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        var options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true
        ]
        if let limit {
            options[kCGImageSourceThumbnailMaxPixelSize] = limit
        } else if let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let width = properties[kCGImagePropertyPixelWidth] as? Int,
                  let height = properties[kCGImagePropertyPixelHeight] as? Int {
            options[kCGImageSourceThumbnailMaxPixelSize] = max(width, height)
        }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
