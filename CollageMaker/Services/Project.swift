import Foundation

nonisolated struct Project: Codable, Sendable {
    var version = 1
    var jobs: [CollageJob] = []
    var layout = CollageLayout.grid2x2
    var ratio = AspectRatio.ratio3x2
    var autoRotate = true
    var settings = ExportSettings()

    func save(to url: URL) throws {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try encoder.encode(self).write(to: url, options: .atomic)
    }

    static func open(_ url: URL) throws -> Project {
        var project = try PropertyListDecoder().decode(Self.self, from: Data(contentsOf: url))
        guard project.version == 1, CollageLayout.allCases.contains(project.layout),
              (4...6000).contains(project.settings.width), (0...1).contains(project.settings.quality),
              Set(project.jobs.map(\.id)).count == project.jobs.count else { throw CocoaError(.fileReadCorruptFile) }
        var ids = Set<UUID>()
        for (index, job) in project.jobs.enumerated() {
            guard CollageLayout.allCases.contains(job.layout), job.layout.capacity == project.layout.capacity,
                  !job.images.isEmpty, job.images.count <= job.layout.capacity,
                  !job.isIncomplete || index == project.jobs.count - 1 else { throw CocoaError(.fileReadCorruptFile) }
            for item in job.images {
                let crop = item.crop
                let a = item.adjustment
                guard ids.insert(item.id).inserted, (0...1).contains(crop.x), (0...1).contains(crop.y),
                      (1...2).contains(crop.zoom), [0,90,180,270].contains(crop.rotation),
                      [a.brightness,a.contrast,a.saturation,a.exposure,a.sharpen].allSatisfy({ $0.isFinite }),
                      item.decode(limit: 32) != nil else { throw CocoaError(.fileReadCorruptFile) }
            }
            project.jobs[index].invalidate()
        }
        return project
    }
}
