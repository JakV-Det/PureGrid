import CoreGraphics
import Foundation

/// Estimate the batch from up to three evenly spaced examples, without writing files.
nonisolated struct ExportEstimate: Sendable {
    struct Key: Equatable, Sendable {
        let width: Int
        let format: ExportFormat
        let quality: Double
        let count: Int
        let pixels: Int
        let layouts: [CollageLayout]
        let ratios: [AspectRatio]
        let images: [[PreviewKey]]
        let crops: [[CropOffset]]
    }

    let key: Key
    private let samples: [CollageJob]
    private let settings: ExportSettings

    init(jobs: [CollageJob], settings: ExportSettings) {
        self.settings = settings
        if jobs.count <= 3 {
            samples = jobs
        } else {
            samples = [jobs[0], jobs[jobs.count / 2], jobs[jobs.count - 1]]
        }
        let width = settings.width
        let pixels = jobs.reduce(0) { total, job in
            total + width * Int(job.aspectRatio.size(forWidth: CGFloat(width)).height.rounded())
        }
        key = Key(width: width, format: settings.format, quality: settings.format == .png ? 1 : settings.quality,
                  count: jobs.count, pixels: pixels, layouts: samples.map(\.layout), ratios: samples.map(\.aspectRatio),
                  images: samples.map { job in
                      job.images.map { PreviewKey($0, autoRotate: job.autoRotate, limit: width) }
                  }, crops: samples.map { $0.images.map(\.crop) })
    }

    func totalBytes() throws -> Int64 {
        guard !samples.isEmpty else { return 0 }
        var bytes = 0
        var pixels = 0
        for job in samples {
            try Task.checkCancellation()
            try autoreleasepool {
                let width = min(settings.width, 1200)
                let image = try CollageEngine.render(job, width: width, decodeLimit: 2400)
                try Task.checkCancellation()
                bytes += try settings.encode(image).count
                pixels += image.width * image.height
            }
        }
        return Int64((Double(bytes) * Double(key.pixels) / Double(pixels)).rounded())
    }
}

// Serialize estimates and keep cancellation tied to the SwiftUI task.
actor EstimateWorker {
    static let shared = EstimateWorker()

    func calculate(_ estimate: ExportEstimate) throws -> Int64 {
        try estimate.totalBytes()
    }
}
