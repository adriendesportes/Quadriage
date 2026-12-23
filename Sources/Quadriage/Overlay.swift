import AppKit
import QuadriageCore

/// Dessine les miniatures des quadrillages.
final class PaletteView: NSView {
    var layout: PaletteLayout? { didSet { needsDisplay = true } }
    var selection: ZoneSelection? { didSet { if selection != oldValue { needsDisplay = true } } }
    /// Touches affichées dans les cases, pour le choix au clavier.
    var showsKeys = false { didSet { needsDisplay = true } }

    static let keys = (1...9).map(String.init) + "ABCDEFGHIJKLMNOPQRSTUVWXYZ".map(String.init)

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        guard let layout else { return }
        var keyIndex = 0
        for item in layout.items {
            let isTarget = selection?.quadrillageID == item.quadrillage.id
            for zone in item.zones {
                let selected = isTarget && selection.map { $0.span.intersects(zone.span) } == true
                let rect = zone.rect.insetBy(dx: 1.5, dy: 1.5)
                let path = NSBezierPath(roundedRect: rect, xRadius: 4, yRadius: 4)
                (selected ? NSColor.controlAccentColor : NSColor.labelColor.withAlphaComponent(0.13)).setFill()
                path.fill()
                if !selected {
                    NSColor.labelColor.withAlphaComponent(0.22).setStroke()
                    path.lineWidth = 1
                    path.stroke()
                }
                if showsKeys, keyIndex < Self.keys.count {
                    draw(Self.keys[keyIndex], in: rect, font: .systemFont(ofSize: 14, weight: .semibold),
                         color: selected ? .alternateSelectedControlTextColor : .labelColor)
                }
                keyIndex += 1
            }
            draw(item.quadrillage.name, in: item.label, font: .systemFont(ofSize: 11, weight: isTarget ? .semibold : .regular),
                 color: isTarget ? .labelColor : .secondaryLabelColor)
        }
    }

    private func draw(_ text: String, in rect: CGRect, font: NSFont, color: NSColor) {
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineBreakMode = .byTruncatingTail
        let string = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
        let height = min(string.size().height, rect.height)
        string.draw(with: CGRect(x: rect.minX, y: rect.midY - height / 2, width: rect.width, height: height),
                    options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }

    /// Zone associée à une touche.
    func selection(forKey key: String) -> ZoneSelection? {
        guard let layout, let index = Self.keys.firstIndex(of: key) else { return nil }
        let all = layout.items.flatMap { item in item.zones.map { (item.quadrillage, $0.span) } }
        guard index < all.count else { return nil }
        let (q, span) = all[index]
        return ZoneSelection(quadrillageID: q.id, span: span, rect: q.normalizedRect(of: span))
    }
}

private final class PreviewView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 2), xRadius: 10, yRadius: 10)
        NSColor.controlAccentColor.withAlphaComponent(0.28).setFill()
        path.fill()
        NSColor.controlAccentColor.setStroke()
        path.lineWidth = 3
        path.stroke()
    }
}

private final class PalettePanel: NSPanel {
    var acceptsKeys = false
    var onKey: ((NSEvent) -> Void)?
    override var canBecomeKey: Bool { acceptsKeys }
    override func keyDown(with event: NSEvent) { onKey?(event) }
    override func cancelOperation(_ sender: Any?) {}
}

/// La palette de miniatures et l'aperçu en taille réelle. Elle ne déplace aucune fenêtre.
@MainActor
final class Overlay {
    private let palette = PalettePanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    private let preview = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
    private let view = PaletteView()
    private var screen: NSScreen?
    private var anchor: ZoneSelection?
    private var gap: CGFloat = 0

    private(set) var isVisible = false
    private(set) var selection: ZoneSelection?

    /// Appelé quand une touche est pressée en mode clavier : la zone, ou nil pour annuler.
    private var onChoice: ((ZoneSelection?) -> Void)?

    init() {
        for panel in [palette, preview] {
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.ignoresMouseEvents = true
            panel.hidesOnDeactivate = false
            panel.isReleasedWhenClosed = false
            panel.animationBehavior = .none
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        }
        palette.level = .popUpMenu
        palette.hasShadow = true
        palette.acceptsMouseMovedEvents = true
        preview.level = .floating
        preview.hasShadow = false
        preview.contentView = PreviewView()

        let background = NSVisualEffectView()
        background.material = .popover
        background.state = .active
        background.blendingMode = .behindWindow
        background.maskImage = Self.mask(radius: 18)
        view.autoresizingMask = [.width, .height]
        background.addSubview(view)
        palette.contentView = background
        palette.onKey = { [weak self] in self?.handleKey($0) }
    }

    private static func mask(radius: CGFloat) -> NSImage {
        let side = radius * 2 + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }

    /// Cadre où ira la fenêtre pour la sélection en cours.
    var target: (frame: CGRect, area: CGRect)? {
        guard let selection, let screen else { return nil }
        return (ZoneGeometry.frame(for: selection.rect, in: screen.visibleFrame, gap: gap), screen.visibleFrame)
    }

    func show(on screen: NSScreen, pointer: CGPoint, model: AppModel) {
        let grids = model.enabledQuadrillages
        guard !grids.isEmpty else { return }
        self.screen = screen
        gap = model.gap
        anchor = nil
        let layout = PaletteLayout(quadrillages: grids, area: screen.visibleFrame,
                                   thumbnailWidth: model.paletteSize.thumbnailWidth,
                                   position: model.palettePosition, pointer: pointer)
        select(nil)
        view.showsKeys = false
        view.layout = layout
        palette.setFrame(layout.frame, display: true)
        view.frame = palette.contentView?.bounds ?? .zero
        palette.invalidateShadow()
        if !isVisible {
            isVisible = true
            palette.alphaValue = 0
            palette.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup {
                $0.duration = 0.12
                palette.animator().alphaValue = 1
            }
        }
    }

    /// Suit le pointeur pendant un glisser. Avec ⇧, la sélection s'étend depuis la première zone.
    func track(_ point: CGPoint, extending: Bool, model: AppModel) {
        guard isVisible else { return }
        // Au clavier, la palette reste sur l'écran de la fenêtre à placer.
        if onChoice == nil, let current = WindowService.screen(at: point), current != screen {
            show(on: current, pointer: point, model: model)
        }
        guard let hit = view.layout?.selection(at: point) else {
            if !extending { anchor = nil }
            return select(nil)
        }
        if extending {
            let start = anchor.flatMap { $0.quadrillageID == hit.quadrillageID ? $0 : nil } ?? hit
            anchor = start
            select(view.layout?.extend(start, to: hit))
        } else {
            anchor = nil
            select(hit)
        }
    }

    func hide() {
        guard isVisible else { return }
        isVisible = false
        onChoice = nil
        palette.acceptsKeys = false
        palette.ignoresMouseEvents = true
        palette.orderOut(nil)
        select(nil)
    }

    private func select(_ new: ZoneSelection?) {
        guard new != selection else { return }
        selection = new
        view.selection = new
        guard let target else { return preview.orderOut(nil) }
        if preview.isVisible, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            NSAnimationContext.runAnimationGroup {
                $0.duration = 0.12
                preview.animator().setFrame(target.frame, display: true)
            }
        } else {
            preview.setFrame(target.frame, display: true)
            preview.orderFrontRegardless()
        }
    }

    // MARK: Choix au clavier

    func choose(on screen: NSScreen, pointer: CGPoint, model: AppModel, completion: @escaping (ZoneSelection?) -> Void) {
        show(on: screen, pointer: pointer, model: model)
        guard isVisible else { return }
        onChoice = completion
        view.showsKeys = true
        palette.acceptsKeys = true
        palette.ignoresMouseEvents = false
        palette.makeKeyAndOrderFront(nil)
    }

    private func handleKey(_ event: NSEvent) {
        guard let onChoice else { return }
        let code = Int(event.keyCode)
        if code == 53 { return onChoice(nil) }
        let digit = KeyNames.digitRow.firstIndex(of: code).map { "\($0 + 1)" }
        let key = digit ?? event.charactersIgnoringModifiers?.uppercased() ?? ""
        if let choice = view.selection(forKey: key) {
            select(choice)
            onChoice(choice)
        } else {
            NSSound.beep()
        }
    }
}
