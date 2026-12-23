import CoreGraphics
import Foundation

/// Calculs de placement. Sauf mention contraire, les rectangles d'écran sont en
/// coordonnées Cocoa (origine en bas à gauche) et les rectangles normalisés vont
/// de 0 à 1 avec l'origine en haut à gauche.
public enum ZoneGeometry {
    /// Bascule entre les coordonnées Cocoa et celles de l'accessibilité (origine en haut
    /// à gauche de l'écran principal). L'opération est sa propre inverse.
    public static func flip(_ rect: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    /// Cadre d'une zone, avec le même espacement entre les fenêtres et contre les bords.
    public static func frame(for zone: CGRect, in area: CGRect, gap: CGFloat) -> CGRect {
        let half = gap / 2
        let inner = area.insetBy(dx: half, dy: half)
        // On arrondit les bords, pas les tailles : deux zones voisines restent jointives.
        let left = (inner.minX + zone.minX * inner.width).rounded()
        let right = (inner.minX + zone.maxX * inner.width).rounded()
        let top = (inner.maxY - zone.minY * inner.height).rounded()
        let bottom = (inner.maxY - zone.maxY * inner.height).rounded()
        return CGRect(x: left + half, y: bottom + half,
                      width: max(1, right - left - gap), height: max(1, top - bottom - gap))
    }

    /// Certaines apps imposent une taille minimale. La fenêtre garde alors le bord de l'écran
    /// que sa zone touche, au lieu de déborder.
    public static func settle(size: CGSize, target: CGRect, area: CGRect, gap: CGFloat) -> CGRect {
        let tolerance = gap + 2
        let touchesRight = area.maxX - target.maxX <= tolerance && target.minX - area.minX > tolerance
        let touchesBottom = target.minY - area.minY <= tolerance && area.maxY - target.maxY > tolerance
        let x = touchesRight ? target.maxX - size.width : target.minX
        let y = touchesBottom ? target.minY : target.maxY - size.height
        return CGRect(origin: CGPoint(x: x, y: y), size: size)
    }

    /// Position relative d'une fenêtre dans un écran.
    public static func normalize(_ frame: CGRect, in area: CGRect) -> CGRect {
        CGRect(x: (frame.minX - area.minX) / area.width,
               y: (area.maxY - frame.maxY) / area.height,
               width: frame.width / area.width,
               height: frame.height / area.height)
    }

    public static func denormalize(_ rect: CGRect, in area: CGRect) -> CGRect {
        CGRect(x: area.minX + rect.minX * area.width,
               y: area.maxY - rect.maxY * area.height,
               width: rect.width * area.width,
               height: rect.height * area.height).integral
    }

    /// Mosaïque pour `count` fenêtres ; la dernière rangée s'étire pour ne pas laisser de trou.
    public static func automaticTiles(count: Int, landscape: Bool = true) -> [CGRect] {
        guard count > 0 else { return [] }
        let perLine = Int(Double(count).squareRoot().rounded(.up))
        let lines = (count + perLine - 1) / perLine
        return (0..<count).map { i in
            let line = i / perLine
            let inLine = line == lines - 1 ? count - perLine * (lines - 1) : perLine
            let a = CGFloat(i % perLine) / CGFloat(inLine), aSize = 1 / CGFloat(inLine)
            let b = CGFloat(line) / CGFloat(lines), bSize = 1 / CGFloat(lines)
            return landscape ? CGRect(x: a, y: b, width: aSize, height: bSize)
                             : CGRect(x: b, y: a, width: bSize, height: aSize)
        }
    }

    /// Rend sa taille d'origine à une fenêtre qu'on vient de sortir de sa zone, en gardant
    /// le pointeur au même endroit relatif de la barre de titre.
    public static func restored(size: CGSize, from frame: CGRect, pointer: CGPoint) -> CGRect {
        let ratio = frame.width > 0 ? min(max((pointer.x - frame.minX) / frame.width, 0), 1) : 0.5
        return CGRect(x: (pointer.x - ratio * size.width).rounded(), y: frame.maxY - size.height,
                      width: size.width, height: size.height)
    }
}

/// Distingue le déplacement d'une fenêtre de son redimensionnement.
public enum DragKind: Equatable, Sendable {
    case still, move, resize

    public static func classify(from a: CGRect, to b: CGRect, tolerance t: CGFloat = 1) -> DragKind {
        func same(_ x: CGFloat, _ y: CGFloat) -> Bool { abs(x - y) <= t }
        let sameSize = same(a.width, b.width) && same(a.height, b.height)
        if sameSize { return same(a.minX, b.minX) && same(a.minY, b.minY) ? .still : .move }
        // Un redimensionnement garde sur chaque axe un bord fixe (ou le centre, avec ⌥).
        // Sinon c'est macOS qui rend sa taille à une fenêtre qu'on détache d'un bord.
        let anchoredX = same(a.minX, b.minX) || same(a.maxX, b.maxX) || same(a.midX, b.midX)
        let anchoredY = same(a.minY, b.minY) || same(a.maxY, b.maxY) || same(a.midY, b.midY)
        return anchoredX && anchoredY ? .resize : .move
    }
}
