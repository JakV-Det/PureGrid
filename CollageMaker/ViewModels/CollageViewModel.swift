import SwiftUI
import UniformTypeIdentifiers

nonisolated enum ImportSource: Sendable {
    case file(URL)
    case bytes(Data, String)
    case photo(String, @Sendable () async throws -> Data?)

    func read() async throws -> ImageItem {
        switch self {
        case .file(let url):
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            return try ImageItem(data: Data(contentsOf: url), filename: url.lastPathComponent)
        case .photo(let name, let load):
            guard let data = try await load() else { throw CocoaError(.fileReadUnknown) }
            return ImageItem(data: data, filename: name)
        case .bytes(let data, let name):
            return ImageItem(data: data, filename: name)
        }
    }
}

nonisolated struct ImportResult: Sendable {
    var loadedCount = 0
    var skippedFiles: [String] = []
    var hasSkippedFiles: Bool { !skippedFiles.isEmpty }
}

@Observable @MainActor
final class CollageViewModel {
    private(set) var project = Project()
    var jobs: [CollageJob] { project.jobs }
    var allImages: [ImageItem] { jobs.flatMap(\.images) }
    var completedCount: Int { jobs.filter { $0.status == .completed }.count }
    var pendingCount: Int { jobs.filter { $0.status == .pending }.count }
    var hasPendingJobs: Bool { pendingCount > 0 }
    var lastImportResult: ImportResult?
    var message: String?
    var outputDirectory: URL? {
        didSet {
            if oldValue != outputDirectory && !isProcessing { resetExports() }
        }
    }
    var isProcessing = false
    var busy = false
    var processedCount = 0
    var totalToProcess = 0
    @ObservationIgnored weak var undoManager: UndoManager?
    @ObservationIgnored private var worker: Task<URL, Error>?
    private var cancelled = false
    private let bookmarkKey = "outputDirectoryBookmark"

    init() {
        guard let data = UserDefaults.standard.data(forKey: bookmarkKey) else { return }
        var stale = false
        if let url = try? URL(resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI],
                              relativeTo: nil, bookmarkDataIsStale: &stale) {
            outputDirectory = url
            if stale { remember(url) }
        }
    }

    private func remember(_ url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
            UserDefaults.standard.set(data, forKey: bookmarkKey)
        } catch { message = error.localizedDescription }
    }

    func selectOutputDirectory() async {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        if await panel.begin() == .OK, let url = panel.url {
            outputDirectory = url
            remember(url)
        }
    }

    private func replace(_ next: Project) {
        guard !isProcessing else { return }
        let previous = project
        undoManager?.registerUndo(withTarget: self) { $0.replace(previous) }
        project = next
    }

    var selectedLayout: CollageLayout {
        get { project.layout }
        set {
            guard newValue != project.layout else { return }
            var next = project
            next.layout = newValue
            regroup(allImages, into: &next, resetLayout: true)
            replace(next)
        }
    }

    var selectedAspectRatio: AspectRatio {
        get { project.ratio }
        set {
            var next = project
            next.ratio = newValue
            for i in next.jobs.indices {
                next.jobs[i].aspectRatio = newValue
                next.jobs[i].invalidate()
            }
            replace(next)
        }
    }

    var autoRotate: Bool {
        get { project.autoRotate }
        set {
            var next = project
            next.autoRotate = newValue
            for i in next.jobs.indices {
                next.jobs[i].autoRotate = newValue
                next.jobs[i].invalidate()
            }
            replace(next)
        }
    }

    var settings: ExportSettings {
        get { project.settings }
        set {
            guard !isProcessing else { return }
            if newValue.changesOutput(comparedTo: project.settings) { resetExports() }
            project.settings = newValue
        }
    }

    private func resetExports() {
        for i in project.jobs.indices where project.jobs[i].status != .pending {
            project.jobs[i].invalidate()
        }
    }

    var exportCandidates: [CollageJob] {
        hasPendingJobs ? jobs.filter { $0.status == .pending } : jobs
    }

    func binding(for job: CollageJob) -> Binding<CollageJob> {
        Binding(get: { self.jobs.first { $0.id == job.id } ?? job }, set: { edited in
            guard let index = self.jobs.firstIndex(where: { $0.id == job.id }) else { return }
            var next = self.project
            next.jobs[index] = edited
            next.jobs[index].invalidate()
            self.replace(next)
        })
    }

    private func regroup(_ images: [ImageItem], into next: inout Project, resetLayout: Bool = false) {
        let capacity = next.layout.capacity
        let old = Dictionary(uniqueKeysWithValues: jobs.map { ($0.images.map(\.id), $0) })
        next.jobs = stride(from: 0, to: images.count, by: capacity).map { start in
            let batch = Array(images[start..<min(start + capacity, images.count)])
            if !resetLayout, let match = old[batch.map(\.id)] { return match }
            if !resetLayout, jobs.indices.contains(start / capacity) {
                var job = jobs[start / capacity]
                job.id = UUID()
                job.images = batch
                job.invalidate()
                return job
            }
            return CollageJob(images: batch, aspectRatio: next.ratio, layout: next.layout, autoRotate: next.autoRotate)
        }
    }

    func setImages(_ items: [ImageItem]) {
        var next = project
        regroup(items, into: &next)
        replace(next)
    }

    func moveImage(from source: Int, to destination: Int) {
        var items = allImages
        guard items.indices.contains(source), (0...items.count).contains(destination) else { return }
        items.move(fromOffsets: [source], toOffset: destination)
        setImages(items)
    }

    func swapImages(from source: Int, to destination: Int) {
        var items = allImages
        guard items.indices.contains(source), items.indices.contains(destination) else { return }
        items.swapAt(source, destination)
        setImages(items)
    }

    func removeImage(at index: Int) {
        var items = allImages
        guard items.indices.contains(index) else { return }
        items.remove(at: index)
        setImages(items)
    }

    func removeJob(_ job: CollageJob) { setImages(jobs.filter { $0.id != job.id }.flatMap(\.images)) }
    func clearCompleted() { setImages(jobs.filter { $0.status != .completed }.flatMap(\.images)) }
    func clearAll() { setImages([]) }
    func dismissImportResult() { lastImportResult = nil }

    func chooseImages() async {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        if await panel.begin() == .OK { await addImages(from: panel.urls.map(ImportSource.file)) }
    }

    func applyToAll(_ effects: ImageAdjustment) {
        var next = project
        for i in next.jobs.indices {
            for j in next.jobs[i].images.indices where next.jobs[i].images[j].adjustment != effects {
                next.jobs[i].images[j].adjustment = effects
                next.jobs[i].invalidate()
            }
        }
        replace(next)
    }

    func addImages(from sources: [ImportSource]) async {
        guard !busy, !isProcessing else { return }
        busy = true
        defer { busy = false }
        let (items, result) = await Task.detached {
            var items: [ImageItem] = []
            var result = ImportResult()
            for source in sources {
                do {
                    let item = try await source.read()
                    guard item.decode(limit: 64) != nil else {
                        result.skippedFiles.append(item.filename)
                        continue
                    }
                    items.append(item)
                } catch {
                    if case .photo(let name, _) = source {
                        result.skippedFiles.append("\(name) – \(error.localizedDescription)")
                    } else {
                        result.skippedFiles.append(error.localizedDescription)
                    }
                }
            }
            result.loadedCount = items.count
            return (items, result)
        }.value
        if !items.isEmpty { setImages(allImages + items) }
        lastImportResult = result
    }

    func cancel() {
        cancelled = true
        worker?.cancel()
    }

    func prepareForExport(_ id: UUID) {
        guard !isProcessing, let i = jobs.firstIndex(where: { $0.id == id }) else { return }
        project.jobs[i].invalidate()
    }

    func retry() async {
        guard !isProcessing, !busy else { return }
        for i in jobs.indices where jobs[i].status == .failed { project.jobs[i].invalidate() }
        await processAllJobs()
    }

    func processAllJobs(includeCompleted: Bool = false) async {
        guard !isProcessing, !busy, !jobs.isEmpty else { return }
        isProcessing = true
        cancelled = false
        defer { isProcessing = false; worker = nil }
        if outputDirectory == nil { await selectOutputDirectory() }
        guard let directory = outputDirectory, !cancelled else { return }
        if includeCompleted || !hasPendingJobs { resetExports() }
        let access = directory.startAccessingSecurityScopedResource()
        defer { if access { directory.stopAccessingSecurityScopedResource() } }
        processedCount = 0
        totalToProcess = pendingCount
        var failures: [String] = []
        let config = settings
        for i in jobs.indices where jobs[i].status == .pending {
            if cancelled { break }
            let job = jobs[i]
            project.jobs[i].status = .processing
            let task = Task.detached { try config.export(job, index: i, directory: directory) }
            worker = task
            do {
                let url = try await task.value
                project.jobs[i].outputURL = url
                project.jobs[i].status = .completed
            } catch is CancellationError {
                project.jobs[i].invalidate()
                break
            } catch {
                failures.append("Collage \(i + 1) – \(error.localizedDescription)")
                project.jobs[i].status = .failed
                project.jobs[i].errorMessage = error.localizedDescription
            }
            processedCount += 1
        }
        if !failures.isEmpty { message = failures.prefix(3).joined(separator: "\n") }
    }

    func projectFile(save: Bool) async {
        guard !busy, !isProcessing else { return }
        busy = true
        defer { busy = false }
        let panel: NSSavePanel = save ? NSSavePanel() : NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "collage", conformingTo: .data) ?? .data]
        if save { panel.nameFieldStringValue = "Projekt.collage" }
        guard await panel.begin() == .OK, let url = panel.url else { return }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            if save {
                let snapshot = project
                try await Task.detached { try snapshot.save(to: url) }.value
            } else {
                let loaded = try await Task.detached { try Project.open(url) }.value
                replace(loaded)
                lastImportResult = nil
            }
        } catch { message = error.localizedDescription }
    }
}
