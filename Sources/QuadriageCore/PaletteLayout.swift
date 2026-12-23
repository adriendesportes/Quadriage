import CoreGraphics
import Foundation

public enum PalettePosition: String, Codable, CaseIterable, Sendable {
    case top, bottom, pointer
}

/// Une zone choisie dans la palette.
public struct ZoneSelection: Equatable, Sendable {
    public var quadrillageID: UUID
    public var span: CellSpan
    public var rect: CGRect

    public init(quadrillageID: UUID, span: CellSpan, rect: CGRect) {
        self.quadrillageID = quadrillageID
        self.span = span
        self.rect = rect
    }
}

/// Disposition de la palette de miniatures. Les rectangles sont relatifs à la palette,
/// origine en haut à gauche ; `frame` est en coordonnées Cocoa.
public struct PaletteLayout: Equatable, Sendable {
    public struct Zone: Equatable, Sendable {
        public var span: CellSpan
        public var rect: CGRect
    }

    public struct Item: Equatable, Sendable {
        public var quadrillage: Quadrillage
        public var thumbnail: CGRect
        public var label: CGRect
        public var zones: [Zone]
    }

    public static let padding: CGFloat = 16
    public static let spacing: CGFloat = 18
    public static let labelHeight: CGFloat = 22

    public private(set) var frame: CGRect
    public private(set) var items: [Item]

    public init(quadrillages: [Quadrillage], area: CGRect, thumbnailWidth: CGFloat,
                position: PalettePosition, pointer: CGPoint) {
        let aspect = area.height / max(area.width, 1)
        let maxWidth = area.width * 0.92 - 2 * Self.padding
        // Sur un écran vertical, la largeur demandée donnerait des miniatures trop hautes.
        var width = aspect > 1 ? thumbnailWidth / aspect : thumbnailWidth
        var perRow = 1, rowCount = 1, size = CGSize.zero, cell = CGSize.zero
        while true {
            cell = CGSize(width: width.rounded(), height: (width * aspect).rounded())
            perRow = max(1, min(quadrillages.count, Int((maxWidth + Self.spacing) / (cell.width + Self.spacing))))
            rowCount = max(1, (quadrillages.count + perRow - 1) / perRow)
            // Lignes équilibrées, sans miniature isolée sur la dernière.
            perRow = max(1, (quadrillages.count + rowCount - 1) / rowCount)
            size = CGSize(
                width: 2 * Self.padding + CGFloat(perRow) * (cell.width + Self.spacing) - Self.spacing,
                height: Self.padding + CGFloat(rowCount) * (cell.height + Self.labelHeight)
                    + CGFloat(rowCount - 1) * 8 + 8)
            if size.height <= area.height * 0.45 || width < 44 { break }
            width *= 0.9
        }

        items = quadrillages.enumerated().map { index, q in
            let line = index / perRow
            let inLine = min(perRow, quadrillages.count - line * perRow)
            let lineWidth = CGFloat(inLine) * (cell.width + Self.spacing) - Self.spacing
            let origin = CGPoint(
                x: (size.width - lineWidth) / 2 + CGFloat(index % perRow) * (cell.width + Self.spacing),
                y: Self.padding + CGFloat(line) * (cell.height + Self.labelHeight + 8))
            let thumb = CGRect(origin: origin, size: cell)
            let zones = q.zones.map { span -> Zone in
                let n = q.normalizedRect(of: span)
                return Zone(span: span, rect: CGRect(x: thumb.minX + n.minX * thumb.width, y: thumb.minY + n.minY * thumb.height,
                                                     width: n.width * thumb.width, height: n.height * thumb.height))
            }
            let label = CGRect(x: thumb.minX - Self.spacing / 2, y: thumb.maxY + 4,
                               width: thumb.width + Self.spacing, height: Self.labelHeight - 4)
            return Item(quadrillage: q, thumbnail: thumb, label: label, zones: zones)
        }

        let margin: CGFloat = 14
        var origin = CGPoint(x: area.midX - size.width / 2, y: area.maxY - margin - size.height)
        switch position {
        case .top: break
        case .bottom: origin.y = area.minY + margin
        case .pointer:
            // Sous le pointeur, ou au-dessus s'il n'y a pas la place.
            let distance: CGFloat = 36
            origin.x = pointer.x - size.width / 2
            origin.y = pointer.y - distance - size.height
            if origin.y < area.minY + margin { origin.y = pointer.y + distance }
            origin.x = min(max(origin.x, area.minX + margin), area.maxX - margin - size.width)
            origin.y = min(max(origin.y, area.minY + margin), area.maxY - margin - size.height)
        }
        frame = CGRect(origin: CGPoint(x: origin.x.rounded(), y: origin.y.rounded()), size: size)
    }

    /// Zone sous un point de l'écran (coordonnées Cocoa).
    public func selection(at point: CGPoint) -> ZoneSelection? {
        let local = CGPoint(x: point.x - frame.minX, y: frame.maxY - point.y)
        guard let item = items.first(where: { $0.thumbnail.insetBy(dx: -7, dy: -7).contains(local) }) else { return nil }
        let t = item.thumbnail
        let normalized = CGPoint(x: (local.x - t.minX) / t.width, y: (local.y - t.minY) / t.height)
        guard let span = item.quadrillage.zone(at: normalized) else { return nil }
        return ZoneSelection(quadrillageID: item.quadrillage.id, span: span, rect: item.quadrillage.normalizedRect(of: span))
    }

    /// Étend une sélection jusqu'à une autre zone du même quadrillage.
    public func extend(_ anchor: ZoneSelection, to other: ZoneSelection) -> ZoneSelection {
        guard anchor.quadrillageID == other.quadrillageID,
              let q = items.first(where: { $0.quadrillage.id == anchor.quadrillageID })?.quadrillage else { return other }
        let span = q.boundingSpan(anchor.span, other.span)
        return ZoneSelection(quadrillageID: q.id, span: span, rect: q.normalizedRect(of: span))
    }
}
