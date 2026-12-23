import AppKit
import QuadriageCore

/// Surveille la souris, reconnaît le déplacement d'une fenêtre et la dépose dans la zone choisie.
@MainActor
final class DragController {
    private enum Phase {
        case idle
        /// Bouton enfoncé sur une fenêtre, qui n'a pas encore bougé.
        case watching(WindowSnapshot, start: CGPoint)
        case moving(WindowSnapshot, WindowHandle)
    }

    private let model: AppModel
    private let overlay: Overlay
    private let arranger: Arranger
    private var monitors: [Any] = []
    private var phase = Phase.idle
    private var lastCheck: TimeInterval = 0
    private var cancelled = false
    private var watchdog: Timer?

    init(model: AppModel, overlay: Overlay, arranger: Arranger) {
        self.model = model
        self.overlay = overlay
        self.arranger = arranger
    }

    func start() {
        guard monitors.isEmpty else { return }
        func monitor(_ mask: NSEvent.EventTypeMask, _ action: @escaping @MainActor (NSEvent) -> Void) {
            let m = NSEvent.addGlobalMonitorForEvents(matching: mask) { event in
                MainActor.assumeIsolated { action(event) }
            }
            if let m { monitors.append(m) }
        }
        monitor(.leftMouseDown) { [weak self] _ in self?.mouseDown() }
        monitor(.leftMouseDragged) { [weak self] in self?.mouseDragged($0) }
        monitor(.leftMouseUp) { [weak self] _ in self?.mouseUp() }
        monitor(.flagsChanged) { [weak self] _ in self?.refresh() }
        monitor(.keyDown) { [weak self] event in
            guard let self, event.keyCode == 53, case .moving = phase else { return }
            cancelled = true
            overlay.hide()
        }
    }

    func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        reset()
    }

    private func reset() {
        if case .moving = phase { overlay.hide() }
        phase = .idle
        cancelled = false
        watchdog?.invalidate()
        watchdog = nil
    }

    private func mouseDown() {
        reset()
        guard model.zonesEnabled, !model.enabledQuadrillages.isEmpty else { return }
        let point = NSEvent.mouseLocation
        guard let window = WindowService.visibleWindows().first(where: { $0.frame.contains(point) }),
              window.pid != ProcessInfo.processInfo.processIdentifier, !model.isExcluded(window.pid) else { return }
        phase = .watching(window, start: point)
    }

    private func mouseDragged(_ event: NSEvent) {
        switch phase {
        case .idle: return
        case .moving: refresh()
        case let .watching(window, start):
            let point = NSEvent.mouseLocation
            guard hypot(point.x - start.x, point.y - start.y) > 4, event.timestamp - lastCheck > 0.025 else { return }
            lastCheck = event.timestamp
            guard let current = WindowService.frame(of: window.id) else { return reset() }
            switch DragKind.classify(from: window.frame, to: current) {
            case .still: return
            case .resize: reset()
            case .move: begin(window, current: current)
            }
        }
    }

    private func begin(_ window: WindowSnapshot, current: CGRect) {
        // L'identifiant suffit en général ; le cadre actuel sert de secours.
        let now = WindowSnapshot(id: window.id, pid: window.pid, frame: current)
        guard let handle = WindowService.handle(for: now), WindowService.isArrangeable(handle) else { return reset() }
        phase = .moving(window, handle)
        refresh()
        // Si le relâchement nous échappe (changement de session, veille), la palette ne doit pas rester.
        watchdog = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard NSEvent.pressedMouseButtons & 1 == 0 else { return }
                self?.reset()
            }
        }
    }

    /// Met la palette à jour selon le pointeur et les touches ⌥ et ⇧.
    private func refresh() {
        guard case .moving = phase, !cancelled else { return }
        let flags = NSEvent.modifierFlags
        guard model.activation == .always || flags.contains(.option) else { return overlay.hide() }
        let point = NSEvent.mouseLocation
        if !overlay.isVisible, let screen = WindowService.screen(at: point) {
            overlay.show(on: screen, pointer: point, model: model)
        }
        overlay.track(point, extending: flags.contains(.shift), model: model)
    }

    private func mouseUp() {
        guard case let .moving(window, handle) = phase else { return reset() }
        refresh()
        let target = cancelled ? nil : overlay.target
        let pointer = NSEvent.mouseLocation
        reset()
        // On laisse l'app terminer son propre déplacement avant de la placer.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [arranger, model] in
            if let target {
                arranger.snap(handle, from: window.frame, to: target.frame, area: target.area)
            } else if model.restoresSize {
                arranger.restoreSize(of: handle, startFrame: window.frame, pointer: pointer)
            }
        }
    }
}
