import CoreGraphics
import Foundation

/// Un rectangle de cases dans un quadrillage. Une zone peut couvrir plusieurs cases fusionnées.
public struct CellSpan: Codable, Hashable, Sendable {
    public var column: Int
    public var row: Int
    public var columnSpan: Int
    public var rowSpan: Int

    public init(column: Int, row: Int, columnSpan: Int = 1, rowSpan: Int = 1) {
        self.column = column
        self.row = row
        self.columnSpan = columnSpan
        self.rowSpan = rowSpan
    }

    public var endColumn: Int { column + columnSpan }
    public var endRow: Int { row + rowSpan }
    public var isMerged: Bool { columnSpan > 1 || rowSpan > 1 }

    public func intersects(_ other: CellSpan) -> Bool {
        column < other.endColumn && other.column < endColumn && row < other.endRow && other.row < endRow
    }

    public func union(_ other: CellSpan) -> CellSpan {
        let c = min(column, other.column), r = min(row, other.row)
        return CellSpan(column: c, row: r,
                        columnSpan: max(endColumn, other.endColumn) - c,
                        rowSpan: max(endRow, other.endRow) - r)
    }
}

/// Un quadrillage : des colonnes et des lignes de proportions libres, dont les cases peuvent être fusionnées.
/// Les zones couvrent toujours toute la surface, sans chevauchement.
public struct Quadrillage: Codable, Identifiable, Equatable, Sendable {
    public static let maximumDivisions = 8
    public static let minimumFraction = 0.05

    public var id: UUID
    public var name: String
    public var isEnabled: Bool
    public private(set) var columns: [Double]
    public private(set) var rows: [Double]
    public private(set) var zones: [CellSpan]

    public init(id: UUID = UUID(), name: String, isEnabled: Bool = true, columns: [Double], rows: [Double], merging merges: [CellSpan] = []) {
        self.id = id
        self.name = name
        self.isEnabled = isEnabled
        self.columns = Self.normalized(columns)
        self.rows = Self.normalized(rows)
        self.zones = []
        for r in self.rows.indices {
            for c in self.columns.indices { zones.append(CellSpan(column: c, row: r)) }
        }
        for m in merges { merge(m, m) }
    }

    public init(name: String, columnCount: Int, rowCount: Int) {
        self.init(name: name,
                  columns: Array(repeating: 1, count: max(1, columnCount)),
                  rows: Array(repeating: 1, count: max(1, rowCount)))
    }

    private static func normalized(_ values: [Double]) -> [Double] {
        let total = values.reduce(0, +)
        guard total > 0 else { return [1] }
        return values.map { $0 / total }
    }

    // MARK: Lecture

    /// Positions des séparations, de 0 à 1 inclus.
    public var columnEdges: [Double] { Self.edges(columns) }
    public var rowEdges: [Double] { Self.edges(rows) }

    private static func edges(_ values: [Double]) -> [Double] {
        var result = [0.0]
        for v in values { result.append(result.last! + v) }
        result[result.count - 1] = 1
        return result
    }

    /// Rectangle de 0 à 1, origine en haut à gauche.
    public func normalizedRect(of span: CellSpan) -> CGRect {
        let x = columnEdges, y = rowEdges
        return CGRect(x: x[span.column], y: y[span.row],
                      width: x[span.endColumn] - x[span.column],
                      height: y[span.endRow] - y[span.row])
    }

    public func zone(at point: CGPoint) -> CellSpan? {
        let x = min(max(point.x, 0), 1), y = min(max(point.y, 0), 1)
        let c = columnEdges.dropFirst().firstIndex { x < $0 }.map { $0 - 1 } ?? columns.count - 1
        let r = rowEdges.dropFirst().firstIndex { y < $0 }.map { $0 - 1 } ?? rows.count - 1
        return zones.first { $0.intersects(CellSpan(column: c, row: r)) }
    }

    /// Plus petit rectangle qui contient les deux zones sans en couper aucune autre.
    public func boundingSpan(_ a: CellSpan, _ b: CellSpan) -> CellSpan {
        var result = a.union(b)
        while true {
            let grown = zones.filter { $0.intersects(result) }.reduce(result) { $0.union($1) }
            if grown == result { return result }
            result = grown
        }
    }

    // MARK: Modification

    public mutating func merge(_ a: CellSpan, _ b: CellSpan) {
        let span = boundingSpan(a, b)
        zones.removeAll { $0.intersects(span) }
        zones.append(span)
        sortZones()
    }

    public mutating func split(_ zone: CellSpan) {
        guard zone.isMerged, let index = zones.firstIndex(of: zone) else { return }
        zones.remove(at: index)
        for r in zone.row..<zone.endRow {
            for c in zone.column..<zone.endColumn { zones.append(CellSpan(column: c, row: r)) }
        }
        sortZones()
    }

    public mutating func setColumnCount(_ count: Int) {
        let count = min(max(count, 1), Self.maximumDivisions)
        while columns.count < count {
            columns = Self.appendingDivision(columns)
            for r in rows.indices { zones.append(CellSpan(column: columns.count - 1, row: r)) }
        }
        if count < columns.count {
            columns = Self.normalized(Array(columns.prefix(count)))
            zones = zones.compactMap { z in
                guard z.column < count else { return nil }
                var z = z
                z.columnSpan = min(z.endColumn, count) - z.column
                return z
            }
        }
        sortZones()
    }

    public mutating func setRowCount(_ count: Int) {
        let count = min(max(count, 1), Self.maximumDivisions)
        while rows.count < count {
            rows = Self.appendingDivision(rows)
            for c in columns.indices { zones.append(CellSpan(column: c, row: rows.count - 1)) }
        }
        if count < rows.count {
            rows = Self.normalized(Array(rows.prefix(count)))
            zones = zones.compactMap { z in
                guard z.row < count else { return nil }
                var z = z
                z.rowSpan = min(z.endRow, count) - z.row
                return z
            }
        }
        sortZones()
    }

    private static func appendingDivision(_ values: [Double]) -> [Double] {
        let share = 1 / Double(values.count + 1)
        let result = values.map { $0 * (1 - share) } + [share]
        // Une division déjà très fine passerait sous le minimum : on repart de parts égales.
        return result.contains { $0 < minimumFraction } ? result.map { _ in share } : result
    }

    /// Déplace la séparation située après la colonne `index`.
    public mutating func moveColumnDivider(_ index: Int, to position: Double) {
        Self.moveDivider(&columns, index, position)
    }

    /// Déplace la séparation située après la ligne `index`.
    public mutating func moveRowDivider(_ index: Int, to position: Double) {
        Self.moveDivider(&rows, index, position)
    }

    private static let snapPoints: [Double] = [1.0 / 4, 1.0 / 3, 1.0 / 2, 2.0 / 3, 3.0 / 4]

    private static func moveDivider(_ values: inout [Double], _ index: Int, _ position: Double) {
        guard index >= 0, index + 1 < values.count else { return }
        let e = edges(values)
        let snapped = snapPoints.first { abs($0 - position) < 0.012 } ?? (position * 100).rounded() / 100
        let low = e[index] + minimumFraction, high = e[index + 2] - minimumFraction
        guard low <= high else { return }
        let p = min(max(snapped, low), high)
        values[index] = p - e[index]
        values[index + 1] = e[index + 2] - p
    }

    public mutating func equalize() {
        columns = columns.map { _ in 1 / Double(columns.count) }
        rows = rows.map { _ in 1 / Double(rows.count) }
    }

    private mutating func sortZones() {
        zones.sort { ($0.row, $0.column) < ($1.row, $1.column) }
    }

    /// Vérifie qu'un quadrillage relu depuis le disque est cohérent.
    public var isValid: Bool {
        guard !columns.isEmpty, !rows.isEmpty,
              (columns + rows).allSatisfy({ $0.isFinite && $0 > 0 }),
              abs(columns.reduce(0, +) - 1) < 0.001, abs(rows.reduce(0, +) - 1) < 0.001 else { return false }
        var seen = Set<Int>()
        for z in zones {
            guard z.column >= 0, z.row >= 0, z.columnSpan > 0, z.rowSpan > 0,
                  z.endColumn <= columns.count, z.endRow <= rows.count else { return false }
            for r in z.row..<z.endRow {
                for c in z.column..<z.endColumn where !seen.insert(r * columns.count + c).inserted { return false }
            }
        }
        return seen.count == columns.count * rows.count
    }

    // MARK: Modèles

    /// Les quadrillages présents au premier lancement.
    public static var defaults: [Quadrillage] { [halves, quarters, twoThirds, sixCells, wideCenter, full, mainAndStack] }

    public static var halves: Quadrillage { Quadrillage(name: "Moitiés", columnCount: 2, rowCount: 1) }
    public static var quarters: Quadrillage { Quadrillage(name: "Quarts", columnCount: 2, rowCount: 2) }
    public static var twoThirds: Quadrillage { Quadrillage(name: "Deux tiers, un tiers", columns: [2, 1], rows: [1]) }
    public static var sixCells: Quadrillage { Quadrillage(name: "Six cases", columnCount: 3, rowCount: 2) }
    public static var wideCenter: Quadrillage { Quadrillage(name: "Centre large", columns: [1, 2, 1], rows: [1]) }
    public static var full: Quadrillage { Quadrillage(name: "Plein écran", columnCount: 1, rowCount: 1) }
    public static var mainAndStack: Quadrillage {
        Quadrillage(name: "Principale et deux empilées", columns: [2, 1], rows: [1, 1],
                    merging: [CellSpan(column: 0, row: 0, rowSpan: 2)])
    }

    public static var templates: [Quadrillage] {
        [
            halves,
            quarters,
            Quadrillage(name: "Haut et bas", columnCount: 1, rowCount: 2),
            Quadrillage(name: "Tiers", columnCount: 3, rowCount: 1),
            twoThirds,
            mainAndStack,
            wideCenter,
            sixCells,
            full,
        ]
    }
}
