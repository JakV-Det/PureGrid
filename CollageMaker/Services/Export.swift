import Foundation
import ImageIO
import CoreImage
import UniformTypeIdentifiers

nonisolated enum ExportFormat: String, CaseIterable, Codable, Sendable {
    case jpeg = "jpg", png, heic

    var type: UTType {
        switch self {
        case .jpeg: .jpeg
        case .png: .png
        case .heic: .heic
        }
    }
}

nonisolated enum ExportPreset: String, CaseIterable, Sendable {
    case compact = "Kompakt"
    case standard = "Standard"
    case high = "Hoch"
    case maximum = "Maximum"
    case expert = "Experteneinstellung"

    var values: (width: Int, quality: Double)? {
        switch self {
        case .compact: (1600, 0.75)
        case .standard: (2000, 0.90)
        case .high: (4000, 0.95)
        case .maximum: (6000, 1)
        case .expert: nil
        }
    }
}

nonisolated struct ExportSettings: Codable, Sendable {
    var width = 2000
    var format = ExportFormat.jpeg
    var quality = 0.9
    var prefix = "collage"

    // Optional so projects written before presets were introduced still decode.
    private(set) var usesExpertControls: Bool?

    var preset: ExportPreset {
        get {
            if usesExpertControls == true { return .expert }
            return ExportPreset.allCases.first {
                guard let values = $0.values else { return false }
                return width == values.width && quality == values.quality
            } ?? .expert
        }
        set {
            usesExpertControls = newValue == .expert
            if let values = newValue.values {
                width = values.width
                quality = values.quality
            }
        }
    }

    func changesOutput(comparedTo old: Self) -> Bool {
        width != old.width || format != old.format || prefix != old.prefix ||
            (format != .png && quality != old.quality)
    }

    func encode(_ image: CGImage) throws -> Data {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, format.type.identifier as CFString, 1, nil)
        else { throw RenderError.encoding }
        let options: [CFString: Any] = format == .png ? [:] : [kCGImageDestinationLossyCompressionQuality: quality]
        CGImageDestinationAddImage(destination, image, options as CFDictionary)
        let encoded: Data
        if CGImageDestinationFinalize(destination) {
            encoded = data as Data
        } else if format == .heic {
            let context = CIContext(options: [.useSoftwareRenderer: true])
            let compression = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
            guard let bytes = context.heifRepresentation(of: CIImage(cgImage: image), format: .RGBA8,
                    colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, options: [compression: quality]) else {
                throw ExportError.heicUnavailable
            }
            encoded = bytes
        } else {
            throw RenderError.encoding
        }
        return encoded
    }

    func export(_ job: CollageJob, index: Int, directory: URL) throws -> URL {
        let image = try CollageEngine.render(job, width: width)
        try Task.checkCancellation()
        let encoded = try encode(image)
        let clean = prefix.components(separatedBy: CharacterSet(charactersIn: "/:").union(.controlCharacters))
            .joined(separator: "_").trimmingCharacters(in: .whitespacesAndNewlines)
        let stem = "\(clean.isEmpty ? "collage" : clean)_\(index + 1)"
        for number in 1...10000 {
            try Task.checkCancellation()
            let name = number == 1 ? stem : "\(stem)_\(number)"
            let url = directory.appendingPathComponent(name).appendingPathExtension(format.rawValue)
            do {
                try encoded.write(to: url, options: .withoutOverwriting)
                return url
            } catch CocoaError.fileWriteFileExists { continue }
        }
        throw CocoaError(.fileWriteFileExists)
    }
}

nonisolated enum ExportError: LocalizedError {
    case heicUnavailable

    var errorDescription: String? {
        "HEIC konnte nicht codiert werden. Bitte JPEG oder PNG auswählen und erneut versuchen."
    }
}
