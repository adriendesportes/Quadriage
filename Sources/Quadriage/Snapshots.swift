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
        for (suffix, name) in [("clair", NSAppearance.Name.aqua), ("sombre", .darkAqua)] {
            let appearance = NSAppearance(named: name)
            for tab in PreferencesTab.allCases {
                let view = NSHostingView(rootView: PreferencesController.view(for: tab, model: .shared))
                save(view, size: PreferencesController.size, appearance, folder.appendingPathComponent("\(tab)-\(suffix).png"))
            }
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
#endif
