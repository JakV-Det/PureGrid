nonisolated enum CollageLayout: Hashable, Codable, Sendable, Identifiable, CaseIterable {
    case grid(Int, Int)
    case bigLeft, bigTop

    static let grid2x2 = Self.grid(2, 2)
    static let allCases: [Self] = (1...4).flatMap { rows in
        (1...4).map { columns in Self.grid(columns, rows) }
    } + [.bigLeft, .bigTop]

    var id: Self { self }

    var capacity: Int {
        switch self {
        case let .grid(columns, rows): columns * rows
        case .bigLeft, .bigTop: 4
        }
    }

    var rawValue: String {
        switch self {
        case let .grid(columns, rows): "Raster \(columns) × \(rows) (\(capacity))"
        case .bigLeft: "Groß links (1+3)"
        case .bigTop: "Groß oben (1+3)"
        }
    }
}
