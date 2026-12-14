import Foundation
import ImageIO

nonisolated struct ExportRecommendation: Equatable, Sendable {
    let width: Int
    let quality: Double?
    let limitingImage: String?

    func applying(to current: ExportSettings) -> ExportSettings {
        var result = current
        result.preset = .expert
        result.width = width
        if let quality { result.quality = quality }
        return result
    }

    func matches(_ current: ExportSettings) -> Bool {
        current.width == width && (quality == nil || quality == current.quality)
    }

    // Only changes affecting resolution or image selection require a new analysis.
    struct Input: Equatable, Sendable {
        let format: ExportFormat
        let layouts: [CollageLayout]
        let ratios: [AspectRatio]
        let automatic: [Bool]
        let ids: [[UUID]]
        let zooms: [CGFloat]
        let rotations: [Int]

        init(_ jobs: [CollageJob], format: ExportFormat) {
            self.format = format
            layouts = jobs.map(\.layout)
            ratios = jobs.map(\.aspectRatio)
            automatic = jobs.map(\.autoRotate)
            ids = jobs.map { $0.images.map(\.id) }
            zooms = jobs.flatMap { $0.images.map(\.crop.zoom) }
            rotations = jobs.flatMap { $0.images.map(\.crop.rotation) }
        }
    }
}

actor RecommendationWorker {
    static let shared = RecommendationWorker()
    private var cache: [UUID: Photo] = [:]

    private struct Photo {
        let size: CGSize
        let detail: Double

        init(_ item: ImageItem) throws {
            guard let source = CGImageSourceCreateWithData(item.data as CFData, nil),
                  let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let width = properties[kCGImagePropertyPixelWidth] as? Int,
                  let height = properties[kCGImagePropertyPixelHeight] as? Int,
                  width > 0, height > 0 else { throw RenderError.image(item.filename) }
            let orientation = properties[kCGImagePropertyOrientation] as? Int ?? 1
            size = (5...8).contains(orientation) ? CGSize(width: height, height: width)
                                               : CGSize(width: width, height: height)
            detail = Self.edgeDensity(item)
        }

        // Fraction of strong luminance differences between neighboring thumbnail pixels.
        static func edgeDensity(_ item: ImageItem) -> Double {
            guard let image = item.decode(limit: 128) else { return 0.1 }
            let w = image.width, h = image.height
            guard w > 1, h > 1,
                  let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                          bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue),
                  let data = context.data else { return 0.1 }
            context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            let pixels = data.assumingMemoryBound(to: UInt8.self)
            var edges = 0
            for y in 1..<h {
                for x in 1..<w {
                    let i = y * w + x
                    let value = Int(pixels[i])
                    if abs(value - Int(pixels[i - 1])) > 24 { edges += 1 }
                    if abs(value - Int(pixels[i - w])) > 24 { edges += 1 }
                }
            }
            return Double(edges) / Double(2 * (w - 1) * (h - 1))
        }
    }

    func recommend(_ jobs: [CollageJob], format: ExportFormat) throws -> ExportRecommendation? {
        guard !jobs.isEmpty else { return nil }
        var width = 6000
        var limitingImage: String?
        var detail = 0.0
        var available: [[CGSize]] = []
        func frames(_ job: CollageJob, _ width: Int) -> [CGRect] {
            let height = job.aspectRatio.size(forWidth: CGFloat(width)).height.rounded()
            return CollageEngine.calculateFrames(layout: job.layout, width: width, height: Int(height))
        }
        for job in jobs {
            try Task.checkCancellation()
            var sizes: [CGSize] = []
            for item in job.images {
                try Task.checkCancellation()
                let photo = try cache[item.id] ?? autoreleasepool { try Photo(item) }
                if cache.count >= 4096 { cache.removeAll(keepingCapacity: true) }
                cache[item.id] = photo
                detail = max(detail, photo.detail)
                let size = photo.size
                let turn = CollageEngine.rotation(width: Int(size.width), height: Int(size.height),
                                                  autoRotate: job.autoRotate, manual: item.crop.rotation)
                let zoom = max(1, item.crop.zoom)
                sizes.append(turn % 180 == 0
                    ? CGSize(width: size.width / zoom, height: size.height / zoom)
                    : CGSize(width: size.height / zoom, height: size.width / zoom))
            }

            available.append(sizes)
            // All supported ratios and grid divisions have integral edges at this width.
            let reference = 1728
            for (index, rect) in frames(job, reference).prefix(sizes.count).enumerated() {
                let scale = min(sizes[index].width / rect.width, sizes[index].height / rect.height)
                let limit = Int((CGFloat(reference) * scale).rounded(.down))
                if limit < width {
                    width = limit
                    limitingImage = job.images[index].filename
                }
            }
        }

        // At the final common width, a rounded middle cell can gain a pixel
        // even when the canvas shrinks. Recheck all jobs after each correction.
        checkWidth: while width >= 4 {
            try Task.checkCancellation()
            for (job, sizes) in zip(jobs, available) {
                let cells = frames(job, width)
                for i in sizes.indices {
                    guard cells[i].width > 0, cells[i].height > 0 else { return nil }
                    if cells[i].width > sizes[i].width || cells[i].height > sizes[i].height {
                        limitingImage = job.images[i].filename
                        width -= 1
                        continue checkWidth
                    }
                }
            }
            break
        }
        guard width >= 4 else { return nil }

        // Heuristic, favoring the most detailed photo in a mixed batch.
        let quality: Double?
        switch format {
        case .jpeg: quality = detail > 0.18 ? 0.95 : (detail < 0.05 ? 0.85 : 0.90)
        case .heic: quality = detail > 0.18 ? 0.92 : (detail < 0.05 ? 0.80 : 0.86)
        case .png: quality = nil
        }
        return ExportRecommendation(width: width, quality: quality, limitingImage: limitingImage)
    }
}
