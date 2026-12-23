#if DEBUG
import AppKit
import QuadriageCore
import SwiftUI

/// `Quadriage --snapshots <dossier>` : images de l'interface, pour la vérifier sans toucher aux fenêtres ouvertes.
@MainActor
enum Snapshots {
    static func write(to folder: URL) {
        NSApp.setActivationPolicy(.prohibited)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Un quadrillage avec des cases fusionnées en tête, pour montrer l'éditeur. Les réglages sont remis ensuite.
        let saved = AppModel.shared.quadrillages
        let shown = Quadrillage.templates
        AppModel.shared.quadrillages = [shown[5], shown[0], shown[1], shown[3], shown[6]]
        defer { AppModel.shared.quadrillages = saved }
        for (suffix, name) in [("clair", NSAppearance.Name.aqua), ("sombre", .darkAqua)] {
            let appearance = NSAppearance(named: name)
            for tab in PreferencesTab.allCases {
                let view = NSHostingView(rootView: PreferencesController.view(for: tab, model: .shared))
                save(view, size: PreferencesController.size, appearance, folder.appendingPathComponent("\(tab)-\(suffix).png"))
            }
            save(SceneView(), size: SceneView.size, appearance, folder.appendingPathComponent("glisser-\(suffix).png"))
            for (label, grids, keys, index) in [("palette", Quadrillage.defaults, false, 3), ("palette-touches", Quadrillage.templates, true, 9)] {
                let layout = PaletteLayout(quadrillages: grids, area: CGRect(x: 0, y: 0, width: 1512, height: 944),
                                           thumbnailWidth: 150, position: .top, pointer: .zero)
                let view = PaletteView()
                view.layout = layout
                view.showsKeys = keys
                view.selection = view.selection(forKey: PaletteView.keys[index])
                save(view, size: layout.frame.size, appearance, folder.appendingPathComponent("\(label)-\(suffix).png"))
            }
        }
    }

    private static func save(_ view: NSView, size: CGSize, _ appearance: NSAppearance?, _ url: URL) {
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
        window.appearance = appearance
        let container = NSView(frame: CGRect(origin: .zero, size: size))
        container.wantsLayer = true
        view.frame = container.bounds
        container.addSubview(view)
        window.contentView = container
        appearance?.performAsCurrentDrawingAppearance { container.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor }
        window.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.35))
        guard let rep = container.bitmapImageRepForCachingDisplay(in: container.bounds) else { return }
        container.cacheDisplay(in: container.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}

/// Illustration du README : un bureau stylisé, avec la vraie palette et l'aperçu d'une zone.
private final class SceneView: NSView {
    static let size = CGSize(width: 1100, height: 680)

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor { NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: 1) }
        NSGradient(starting: dark ? rgb(24, 34, 58) : rgb(214, 226, 246), ending: dark ? rgb(13, 18, 32) : rgb(176, 197, 232))!.draw(in: bounds, angle: 90)

        drawWindow(CGRect(x: 40, y: 250, width: 470, height: 380), dark: dark)

        let layout = PaletteLayout(quadrillages: [Quadrillage.templates[0], Quadrillage.templates[1], Quadrillage.templates[5]],
                                   area: CGRect(origin: .zero, size: Self.size), thumbnailWidth: 170, position: .top, pointer: .zero)
        // Zone haut droite du quadrillage « Quarts ».
        let quarter = layout.items[1].zones[1]
        let target = CGRect(x: bounds.midX, y: 0, width: bounds.width / 2, height: bounds.height / 2).insetBy(dx: 5, dy: 5)
        let preview = NSBezierPath(roundedRect: target, xRadius: 12, yRadius: 12)
        NSColor.controlAccentColor.withAlphaComponent(0.28).setFill()
        preview.fill()
        NSColor.controlAccentColor.setStroke()
        preview.lineWidth = 3
        preview.stroke()

        let origin = CGPoint(x: (bounds.width - layout.frame.width) / 2, y: 16)
        let pointer = CGPoint(x: origin.x + quarter.rect.midX, y: origin.y + quarter.rect.midY)
        // La fenêtre qu'on tire suit le pointeur, sous la palette.
        drawWindow(CGRect(x: pointer.x - 170, y: pointer.y - 14, width: 380, height: 300), dark: dark)

        let panel = CGRect(origin: origin, size: layout.frame.size)
        withShadow { NSColor.windowBackgroundColor.setFill(); NSBezierPath(roundedRect: panel, xRadius: 18, yRadius: 18).fill() }
        let view = PaletteView(frame: CGRect(origin: .zero, size: panel.size))
        view.layout = layout
        view.selection = ZoneSelection(quadrillageID: layout.items[1].quadrillage.id, span: quarter.span, rect: .zero)
        NSGraphicsContext.saveGraphicsState()
        let move = NSAffineTransform()
        move.translateX(by: origin.x, yBy: origin.y)
        move.concat()
        view.draw(view.bounds)
        NSGraphicsContext.restoreGraphicsState()

        let cursor = NSCursor.arrow
        cursor.image.draw(in: CGRect(x: pointer.x - cursor.hotSpot.x * 1.4, y: pointer.y - cursor.hotSpot.y * 1.4,
                                     width: cursor.image.size.width * 1.4, height: cursor.image.size.height * 1.4),
                          from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    private func withShadow(_ draw: () -> Void) {
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.3)
        shadow.shadowBlurRadius = 24
        shadow.shadowOffset = NSSize(width: 0, height: -8)
        shadow.set()
        draw()
        NSGraphicsContext.restoreGraphicsState()
    }

    private func drawWindow(_ frame: CGRect, dark: Bool) {
        withShadow { (dark ? NSColor(white: 0.17, alpha: 1) : .white).setFill(); NSBezierPath(roundedRect: frame, xRadius: 12, yRadius: 12).fill() }
        for (i, color) in [NSColor.systemRed, .systemYellow, .systemGreen].enumerated() {
            color.setFill()
            NSBezierPath(ovalIn: CGRect(x: frame.minX + 14 + CGFloat(i) * 20, y: frame.minY + 13, width: 12, height: 12)).fill()
        }
        NSColor.labelColor.withAlphaComponent(0.1).setFill()
        for (i, width) in [0.55, 0.85, 0.78, 0.9, 0.4, 0.82, 0.7].enumerated() {
            let y = frame.minY + 56 + CGFloat(i) * 32
            NSBezierPath(roundedRect: CGRect(x: frame.minX + 22, y: y, width: (frame.width - 44) * width, height: 12), xRadius: 6, yRadius: 6).fill()
        }
    }
}
#endif
