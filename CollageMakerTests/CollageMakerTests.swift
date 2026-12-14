import SwiftUI
import AppKit
import Testing
@testable import CollageMaker

@MainActor
struct CollageMakerTests {
    private func sample(detailed: Bool = false) throws -> ImageItem {
        let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 60, pixelsHigh: 120,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let bytes = try #require(bitmap.bitmapData)
        for y in 0..<120 {
            for x in 0..<60 {
                let i = y * bitmap.bytesPerRow + x * 4
                if detailed {
                    let luminance: UInt8 = (x + y).isMultiple(of: 2) ? 255 : 0
                    bytes[i] = luminance
                    bytes[i+1] = luminance
                    bytes[i+2] = luminance
                    bytes[i+3] = 255
                    continue
                }
                bytes[i] = y < 60 ? 255 : 0
                bytes[i+1] = 0
                bytes[i+2] = y < 60 ? 0 : 255
                bytes[i+3] = 255
            }
        }
        let data = try #require(bitmap.representation(using: .png, properties: [:]))
        return ImageItem(data: data, filename: "test.png")
    }

    @Test func editorReusesImageAfterSwitchAndPan() async throws {
        var item = try sample()
        let other = try sample()
        let cache = PreviewCache(megabytes: 8)
        let first = PreviewKey(item, autoRotate: true, limit: PreviewKey.editor)
        let second = PreviewKey(other, autoRotate: true, limit: PreviewKey.editor)
        let rendered = await cache.image(item, key: first)
        let original = try #require(rendered)
        _ = await cache.image(other, key: second)
        item.crop.x = 0.2
        item.crop.zoom = 1.5
        let moved = PreviewKey(item, autoRotate: true, limit: PreviewKey.editor)
        #expect(cache.cached(moved) === original)
        #expect(cache.cached(second) !== original)
    }

    @Test func editorPlaceholderMatchesOnlyCurrentEdits() async throws {
        var item = try sample()
        let small = PreviewKey(item, autoRotate: false, limit: PreviewKey.thumbnail)
        let rendered = await PreviewCache.shared.image(item, key: small)
        let thumbnail = try #require(rendered)
        func placeholder(_ image: ImageItem) -> CGImage? {
            PreviewCache.placeholder(for: PreviewKey(image, autoRotate: false, limit: PreviewKey.editor))
        }
        #expect(placeholder(item) === thumbnail)
        let other = try sample()
        #expect(placeholder(other) == nil)
        item.crop.rotation = 90
        #expect(placeholder(item) == nil)
        item.crop.rotation = 0
        item.adjustment.contrast = 1.2
        #expect(placeholder(item) == nil)
    }

    @Test func doubleClickResetsOnlyEnabledSlider() throws {
        let slider = ResetSlider()
        var effects = ImageAdjustment(brightness: 0.3, contrast: 1.4)
        slider.onReset = { effects.contrast = ImageAdjustment.standard.contrast }
        let click = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: .zero,
            modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
            eventNumber: 1, clickCount: 2, pressure: 1))
        slider.isEnabled = false
        slider.mouseDown(with: click)
        #expect(effects.contrast == 1.4)
        slider.isEnabled = true
        slider.mouseDown(with: click)
        #expect(effects.contrast == 1)
        #expect(effects.brightness == 0.3)
    }

    @Test func framesTileOddCanvas() {
        for layout in CollageLayout.allCases {
            let frames = CollageEngine.calculateFrames(layout: layout, width: 1001, height: 667)
            #expect(frames.count == layout.capacity)
            #expect(frames.reduce(0) { $0 + $1.width * $1.height } == CGFloat(1001 * 667))
            for (i, frame) in frames.enumerated() {
                #expect(frame == frame.integral)
                #expect(CGRect(x: 0, y: 0, width: 1001, height: 667).contains(frame))
                #expect(frames.prefix(i).allSatisfy { !$0.intersects(frame) })
            }
        }
    }

    @Test func editsFollowImage() throws {
        let vm = CollageViewModel()
        let images = try (0..<4).map { _ in try sample() }
        vm.setImages(images)
        var job = vm.jobs[0]
        job.images[0].adjustment.isSepia = true
        job.images[0].crop.zoom = 1.8
        job.swap(0, 3)
        job.swap(0, 4)
        vm.binding(for: job).wrappedValue = job
        vm.setImages(vm.allImages + [try sample()])
        #expect(vm.jobs[0].id == job.id)
        #expect(vm.pendingCount == 2)
        vm.clearCompleted()
        vm.selectedLayout = .grid(3, 1)
        vm.moveImage(from: 3, to: 0)
        #expect(vm.allImages[0].id == images[0].id)
        #expect(vm.allImages[0].crop.zoom == 1.8)
        #expect(vm.allImages[0].adjustment.isSepia)
    }

    @Test func partialAndCompletedQueue() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let vm = CollageViewModel()
        vm.outputDirectory = directory
        vm.settings.width = 120
        vm.setImages([try sample()])
        #expect(vm.hasPendingJobs)
        await vm.processAllJobs()
        #expect(vm.completedCount == 1)
        #expect(!vm.hasPendingJobs)
        vm.setImages(vm.allImages + [try sample()])
        #expect(vm.pendingCount == 1)
        #expect(vm.jobs[0].outputURL == nil)
    }

    @Test func importOrderAndInvalidData() async throws {
        let vm = CollageViewModel()
        let data = try sample().data
        await vm.addImages(from: [.bytes(data, "B"), .bytes(Data(), "bad"), .bytes(data, "A")])
        #expect(vm.allImages.map(\.filename) == ["B", "A"])
        #expect(vm.lastImportResult?.skippedFiles == ["bad"])
        vm.applyToAll(ImageAdjustment(isSepia: true))
        #expect(vm.allImages.allSatisfy { $0.adjustment.isSepia })
    }

    @Test func zoomAndRotation() throws {
        var item = try sample()
        item.crop.rotation = 90
        let image = try #require(CollageEngine.process(item, autoRotate: false))
        #expect(image.width == 120)
        #expect(image.height == 60)
        let bounds = CGRect(x: 0, y: 0, width: 60, height: 60)
        let crop = CropOffset(x: 1, y: 0, zoom: 2)
        let rect = CollageEngine.placement(image, in: bounds, crop: crop)
        #expect(rect == CGRect(x: -180, y: 0, width: 240, height: 120))
    }

    @Test func photoImportKeepsSelectionOrderAndSkipsFailures() async throws {
        let vm = CollageViewModel()
        let existing = try sample()
        vm.setImages([existing])
        let data = existing.data
        await vm.addImages(from: [
            .photo("Foto 1") { try await Task.sleep(for: .milliseconds(10)); return data },
            .photo("Foto 2") { nil },
            .photo("Foto 3") { throw CocoaError(.fileReadUnknown) },
            .photo("Foto 4") { data }
        ])
        #expect(vm.allImages.map(\.filename) == [existing.filename, "Foto 1", "Foto 4"])
        #expect(vm.lastImportResult?.loadedCount == 2)
        #expect(vm.lastImportResult?.skippedFiles.count == 2)
        #expect(vm.allImages[1].id != vm.allImages[2].id)
        #expect(!vm.busy)
    }

    @Test func undoAndRedo() throws {
        let vm = CollageViewModel()
        let manager = UndoManager()
        manager.groupsByEvent = false
        vm.undoManager = manager
        manager.beginUndoGrouping()
        vm.setImages([try sample()])
        manager.endUndoGrouping()
        manager.undo()
        #expect(vm.jobs.isEmpty)
        manager.redo()
        #expect(vm.jobs.count == 1)
    }

    @Test func failedImageAbortsRender() {
        let bad = ImageItem(data: Data(), filename: "bad")
        let job = CollageJob(images: [bad], aspectRatio: .ratio1x1)
        #expect(throws: RenderError.self) { try CollageEngine.render(job, width: 120) }
    }

    @Test func filterAndCrop() throws {
        let fixture = try sample()
        let raw = try #require(fixture.decode())
        #expect(raw.width == 60)
        #expect(raw.height == 120)
        _ = try #require(CollageEngine.process(fixture, autoRotate: true))
        var job = CollageJob(images: [try sample()], aspectRatio: .ratio1x1, layout: .grid(1, 1), autoRotate: false)
        func pixel() throws -> NSColor {
            let image = try CollageEngine.render(job, width: 60)
            return try #require(NSBitmapImageRep(cgImage: image).colorAt(x: 30, y: 30)?.usingColorSpace(.sRGB))
        }
        job.images[0].crop.y = 1
        let top = try pixel()
        #expect(top.redComponent > 0.9)
        job.images[0].crop.y = 0
        let bottom = try pixel()
        #expect(bottom.blueComponent > 0.9)
        job.images[0].adjustment.isGrayscale = true
        let gray = try pixel()
        #expect(abs(gray.redComponent - gray.blueComponent) < 0.02)
    }

    @Test func saveAndReopen() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        var job = CollageJob(images: [try sample()], aspectRatio: .ratio16x9)
        job.images[0].crop.rotation = 90
        job.status = .completed
        let project = Project(jobs: [job])
        try project.save(to: url)
        let loaded = try Project.open(url)
        #expect(loaded.jobs[0].images[0].data == job.images[0].data)
        #expect(loaded.jobs[0].images[0].crop.rotation == 90)
        #expect(loaded.jobs[0].status == .pending)
    }

    @Test func failedExportCanBeRetried() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let vm = CollageViewModel()
        vm.outputDirectory = directory
        vm.settings.width = 120
        vm.setImages([try sample()])
        await vm.processAllJobs()
        #expect(vm.jobs[0].status == .failed)
        #expect(vm.message != nil)
        #expect(!vm.hasPendingJobs)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        await vm.retry()
        #expect(vm.completedCount == 1)
    }

    @Test func repeatExportWithChangedQuality() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let vm = CollageViewModel()
        vm.outputDirectory = directory
        vm.selectedLayout = .grid(1, 1)
        vm.settings.width = 120
        vm.setImages([try sample(), try sample()])
        await vm.processAllJobs()
        let first = vm.jobs.compactMap(\.outputURL)
        #expect(first.count == 2)
        vm.settings.quality = 0.6
        #expect(vm.pendingCount == 2)
        await vm.processAllJobs()
        #expect(vm.completedCount == 2)
        #expect(vm.jobs.compactMap(\.outputURL).allSatisfy { !first.contains($0) })
        await vm.processAllJobs()
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path).count == 6)
        vm.setImages(vm.allImages + [try sample()])
        #expect(vm.exportCandidates.count == 1)
        await vm.processAllJobs(includeCompleted: true)
        #expect(vm.completedCount == 3)
        #expect(vm.totalToProcess == 3)
    }

    @Test func presetsKeepExpertValuesAndDecodeOldSettings() throws {
        let old = Data(#"{"width":1920,"quality":0.82,"format":"jpg","prefix":"Foto"}"#.utf8)
        var settings = try JSONDecoder().decode(ExportSettings.self, from: old)
        #expect(settings.preset == .expert)
        settings.preset = .standard
        #expect(settings.width == 2000)
        #expect(settings.quality == 0.90)
        settings.preset = .expert
        #expect(settings.preset == .expert)
        #expect(settings.width == 2000)
        settings.preset = .high
        #expect(settings.width == 4000)
        #expect(settings.quality == 0.95)
        #expect(settings.prefix == "Foto")
    }

    @Test func estimateMatchesSmallBatch() throws {
        let jobs = try [AspectRatio.ratio3x2, .ratio9x16].map {
            CollageJob(images: [try sample()], aspectRatio: $0)
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        for format in [ExportFormat.jpeg, .png] {
            let config = ExportSettings(width: 320, format: format)
            let estimate = ExportEstimate(jobs: jobs, settings: config)
            let bytes = try estimate.totalBytes()
            var actual: Int64 = 0
            for (index, job) in jobs.enumerated() {
                let url = try config.export(job, index: index, directory: directory)
                actual += Int64(try Data(contentsOf: url).count)
            }
            #expect(bytes == actual)
        }
    }

    @Test func recommendationUsesLayoutZoomAndRotation() async throws {
        let worker = RecommendationWorker()
        var job = CollageJob(images: [try sample()], aspectRatio: .ratio3x2)
        let grid = try await worker.recommend([job], format: .jpeg)
        #expect(grid?.width == 180)
        job.layout = .grid(1, 1)
        let single = try await worker.recommend([job], format: .jpeg)
        #expect(single?.width == 90)
        job.images[0].crop.rotation = 90
        let rotated = try await worker.recommend([job], format: .jpeg)
        #expect(rotated?.width == 60)
        job.images[0].crop.zoom = 2
        let zoomed = try await worker.recommend([job], format: .jpeg)
        #expect(zoomed?.width == 30)
    }

    @Test func recommendationChecksAsymmetricCells() async throws {
        let worker = RecommendationWorker()
        let item = try sample()
        let job = CollageJob(images: [item, try sample()], aspectRatio: .ratio1x1,
                             layout: .bigLeft, autoRotate: false)
        let result = try await worker.recommend([job], format: .jpeg)
        #expect(result?.width == 90)
    }

    @Test func recommendationUsesAllPhotosAndRespectsFormat() async throws {
        let worker = RecommendationWorker()
        let plain = CollageJob(images: [try sample()], aspectRatio: .ratio1x1)
        let detailed = CollageJob(images: [try sample(detailed: true)], aspectRatio: .ratio1x1, layout: .grid(1, 1))
        let first = try await worker.recommend([plain], format: .heic)
        let both = try await worker.recommend([plain, detailed], format: .heic)
        let proposed = try #require(both)
        #expect(proposed.width == 60)
        let detailQuality = try #require(proposed.quality)
        let plainQuality = try #require(first?.quality)
        #expect(detailQuality > plainQuality)
        let current = ExportSettings(format: .heic, prefix: "Fotos")
        let applied = proposed.applying(to: current)
        #expect(applied.format == .heic)
        #expect(applied.prefix == "Fotos")
        #expect(applied.preset == .expert)
        #expect(proposed.matches(applied))
        let png = try await worker.recommend([plain, detailed], format: .png)
        #expect(png?.width == 60)
        #expect(png?.quality == nil)
    }

    @Test func exportWithoutOverwrite() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let job = CollageJob(images: [try sample()], aspectRatio: .ratio16x9)
        for format in [ExportFormat.jpeg, .png] {
            let config = ExportSettings(width: 320, format: format)
            let first = try config.export(job, index: 0, directory: directory)
            let second = try config.export(job, index: 0, directory: directory)
            #expect(first != second)
            let image = try #require(NSBitmapImageRep(data: Data(contentsOf: first)))
            #expect(image.pixelsWide == 320)
            #expect(image.pixelsHigh == 180)
        }
    }
}
