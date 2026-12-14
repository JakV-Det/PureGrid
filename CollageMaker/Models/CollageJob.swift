//
//  CollageJob.swift
//  CollageMaker
//

import AppKit
import Foundation

nonisolated enum JobStatus: String, Codable, Sendable {
    case pending = "Wartend"
    case processing = "Verarbeitung"
    case completed = "Fertig"
    case failed = "Fehler"
}

/// Represents the crop offset and zoom for an image
nonisolated struct CropOffset: Hashable, Codable, Sendable {
    var x: CGFloat = 0.5  // 0.0 = left edge, 1.0 = right edge
    var y: CGFloat = 0.5  // 0.0 = bottom edge, 1.0 = top edge
    var zoom: CGFloat = 1.0  // 1.0 = fit, 2.0 = 2x zoom (allows more pan range)
    var rotation: Int = 0 // 0, 90, 180, 270 (degrees clockwise)

    static let center = CropOffset(x: 0.5, y: 0.5, zoom: 1.0, rotation: 0)
}

/// Helper struct for image adjustments
nonisolated struct ImageAdjustment: Hashable, Codable, Sendable {
    var brightness: Double = 0.0 // -1.0 to 1.0 (0 = neutral)
    var contrast: Double = 1.0   // 0.0 to 4.0 (1 = neutral)
    var saturation: Double = 1.0 // 0.0 to 2.0 (1 = neutral)
    var exposure: Double = 0.0   // -2.0 to 2.0 (0 = neutral)
    var sharpen: Double = 0.0    // 0.0 to 2.0 (0 = none)
    var isGrayscale: Bool = false
    var isSepia: Bool = false

    static let standard = ImageAdjustment()
}

nonisolated struct CollageJob: Identifiable, Codable, Sendable {
    var id = UUID()
    var images: [ImageItem]
    var aspectRatio: AspectRatio
    var layout: CollageLayout = .grid2x2
    var autoRotate = true
    var status: JobStatus = .pending
    var outputURL: URL?
    var errorMessage: String?

    var isIncomplete: Bool { images.count < layout.capacity }

    mutating func invalidate() {
        status = .pending
        outputURL = nil
        errorMessage = nil
    }

    mutating func swap(_ a: Int, _ b: Int) {
        guard images.indices.contains(a), images.indices.contains(b), a != b else { return }
        images.swapAt(a, b)
        invalidate()
    }
}
