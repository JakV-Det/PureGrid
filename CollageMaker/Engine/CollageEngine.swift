import Foundation
import CoreImage
import ImageIO

nonisolated enum CollageEngine {
    private static let software = CIContext(options: [.useSoftwareRenderer: true])
    private static let ciContext = CIContext()
    private static let outputColorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

    static func render(_ job: CollageJob, width: Int, decodeLimit: Int? = nil) throws -> CGImage {
        guard !job.images.isEmpty, job.images.count <= job.layout.capacity,
              (4...6000).contains(width) else { throw RenderError.invalidSize }
        let height = Int(job.aspectRatio.size(forWidth: CGFloat(width)).height.rounded())
        guard let context = createContext(width: width, height: height) else { throw RenderError.invalidSize }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.interpolationQuality = .high
        let frames = calculateFrames(layout: job.layout, width: width, height: height)
        for (index, item) in job.images.enumerated() {
            try Task.checkCancellation()
            try autoreleasepool {
                guard let image = process(item, autoRotate: job.autoRotate, limit: decodeLimit) else {
                    throw RenderError.image(item.filename)
                }
                let rect = frames[index]
                context.saveGState()
                context.clip(to: rect)
                context.draw(image, in: placement(image, in: rect, crop: item.crop))
                context.restoreGState()
            }
        }
        guard let result = context.makeImage() else { throw RenderError.invalidSize }
        return result
    }

    static func placement(_ image: CGImage, in rect: CGRect, crop: CropOffset) -> CGRect {
        let w = CGFloat(image.width), h = CGFloat(image.height)
        let scale = max(rect.width / w, rect.height / h) * max(1, crop.zoom)
        return CGRect(x: rect.minX + (rect.width - w * scale) * crop.x,
                      y: rect.minY + (rect.height - h * scale) * crop.y,
                      width: w * scale, height: h * scale)
    }

    static func rotation(width: Int, height: Int, autoRotate: Bool, manual: Int) -> Int {
        ((autoRotate && height > width ? 90 : 0) + manual) % 360
    }

    static func process(_ item: ImageItem, autoRotate: Bool, limit: Int? = nil) -> CGImage? {
        guard let image = item.decode(limit: limit) else { return nil }
        let degrees = rotation(width: image.width, height: image.height,
                               autoRotate: autoRotate, manual: item.crop.rotation)
        let rotated: CGImage
        if degrees == 0 {
            rotated = image
        } else {
            guard [90, 180, 270].contains(degrees) else { return nil }
            let w = degrees == 180 ? image.width : image.height
            let h = degrees == 180 ? image.height : image.width
            guard let context = createContext(width: w, height: h) else { return nil }
            context.translateBy(x: CGFloat(w) / 2, y: CGFloat(h) / 2)
            context.rotate(by: -CGFloat(degrees) * .pi / 180)
            context.draw(image, in: CGRect(x: -CGFloat(image.width) / 2, y: -CGFloat(image.height) / 2,
                                           width: CGFloat(image.width), height: CGFloat(image.height)))
            guard let output = context.makeImage() else { return nil }
            rotated = output
        }
        guard item.adjustment != .standard else { return rotated }
        var result = CIImage(cgImage: rotated)
        let extent = result.extent
        let effects = item.adjustment
        result = result.applyingFilter("CIColorControls", parameters: [
            kCIInputBrightnessKey: effects.brightness,
            kCIInputContrastKey: effects.contrast,
            kCIInputSaturationKey: effects.saturation
        ])
        if effects.exposure != 0 {
            result = result.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: effects.exposure])
        }
        if effects.sharpen > 0 {
            result = result.clampedToExtent().applyingFilter("CISharpenLuminance",
                parameters: [kCIInputSharpnessKey: effects.sharpen]).cropped(to: extent)
        }
        if effects.isGrayscale { result = result.applyingFilter("CIPhotoEffectNoir") }
        if effects.isSepia { result = result.applyingFilter("CISepiaTone", parameters: [kCIInputIntensityKey: 1]) }
        return ciContext.createCGImage(result, from: extent, format: .RGBA8, colorSpace: outputColorSpace)
            ?? software.createCGImage(result, from: extent)
            ?? monochromeFallback(rotated, effects: effects)
    }

    // Only fall back when every requested operation can be represented.
    private static func monochromeFallback(_ image: CGImage, effects: ImageAdjustment) -> CGImage? {
        guard effects == ImageAdjustment(isGrayscale: true),
              let gray = CGContext(data: nil, width: image.width, height: image.height,
                                   bitsPerComponent: 8, bytesPerRow: 0,
                                   space: CGColorSpaceCreateDeviceGray(),
                                   bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        gray.setFillColor(gray: 1, alpha: 1)
        gray.fill(bounds)
        gray.draw(image, in: bounds)
        return gray.makeImage()
    }

    private static func createContext(width: Int, height: Int) -> CGContext? {
        guard width > 0 && height > 0 else { return nil }

        // Use BGRA format which is most compatible
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue)
            .union(.byteOrder32Little)

        return CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: outputColorSpace,
            bitmapInfo: bitmapInfo.rawValue
        )
    }

    static func calculateFrames(layout: CollageLayout, width: Int, height: Int) -> [CGRect] {
        let w = CGFloat(width), h = CGFloat(height)
        func cell(_ x: Int, _ y: Int, _ columns: Int, _ rows: Int, span: Int = 1, depth: Int = 1) -> CGRect {
            func edge(_ i: Int, _ length: CGFloat, _ count: Int) -> CGFloat {
                (length * CGFloat(i) / CGFloat(count)).rounded()
            }
            let left = edge(x, w, columns), top = edge(y, h, rows)
            let bottom = edge(y + depth, h, rows)
            return CGRect(x: left, y: h - bottom, width: edge(x + span, w, columns) - left, height: bottom - top)
        }
        switch layout {
        case let .grid(columns, rows):
            return (0..<layout.capacity).map { cell($0 % columns, $0 / columns, columns, rows) }
        case .bigLeft:
            return [cell(0, 0, 3, 1, span: 2)] + (0..<3).map { cell(2, $0, 3, 3) }
        case .bigTop:
            return [cell(0, 0, 1, 3, depth: 2)] + (0..<3).map { cell($0, 2, 3, 3) }
        }
    }
}

nonisolated enum RenderError: LocalizedError {
    case invalidSize, image(String), encoding

    var errorDescription: String? {
        switch self {
        case .invalidSize: "Collage konnte nicht erstellt werden."
        case .image(let name): "Fehler beim Verarbeiten von „\(name)“."
        case .encoding: "Bildformat konnte nicht geschrieben werden."
        }
    }
}
