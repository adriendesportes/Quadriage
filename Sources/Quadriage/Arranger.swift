import AppKit
import QuadriageCore

/// Toutes les actions qui déplacent des fenêtres, avec leur annulation.
@MainActor
final class Arranger {
    private struct Move {
        let window: WindowHandle
        let frame: CGRect
    }

    private struct Snapped {
        let original: CGRect
        let frame: CGRect
    }

    private let model: AppModel
    private var history: [[Move]] = []
    private var snapped: [CGWindowID: Snapped] = [:]

    init(model: AppModel) { self.model = model }

    var canUndo: Bool { !history.isEmpty }

    private func remember(_ moves: [Move]) {
        guard !moves.isEmpty else { return }
        history.append(moves)
        if history.count > 30 { history.removeFirst() }
    }

    /// Place une fenêtre et retient sa taille d'avant, pour la lui rendre plus tard.
    private func place(_ window: WindowHandle, from before: CGRect, to target: CGRect, area: CGRect) {
        guard let actual = WindowService.place(window, at: target, area: area, gap: model.gap), let id = window.id else { return }
        let previous = snapped[id]
        let original = previous.flatMap { Self.close($0.frame, before) ? $0.original : nil } ?? before
        if snapped.count > 200 { snapped = snapped.filter { WindowService.frame(of: $0.key) != nil } }
        snapped[id] = Snapped(original: original, frame: actual)
    }

    private static func close(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 4 && abs(a.minY - b.minY) < 4 && abs(a.width - b.width) < 4 && abs(a.height - b.height) < 4
    }

    // MARK: Une fenêtre

    func snap(_ window: WindowHandle, from before: CGRect, to target: CGRect, area: CGRect) {
        remember([Move(window: window, frame: before)])
        place(window, from: before, to: target, area: area)
    }

    /// Une fenêtre sortie de sa zone reprend la taille qu'elle avait avant d'y entrer.
    func restoreSize(of window: WindowHandle, startFrame: CGRect, pointer: CGPoint) {
        guard let id = window.id, let record = snapped[id] else { return }
        snapped[id] = nil
        guard Self.close(record.frame, startFrame), let now = WindowService.frame(of: window),
              abs(now.width - record.frame.width) < 4, abs(now.height - record.frame.height) < 4 else { return }
        remember([Move(window: window, frame: startFrame)])
        WindowService.place(window, at: ZoneGeometry.restored(size: record.original.size, from: now, pointer: pointer))
    }

    func maximize() {
        guard let (window, frame, screen) = active() else { return NSSound.beep() }
        let target = ZoneGeometry.frame(for: CGRect(x: 0, y: 0, width: 1, height: 1), in: screen.visibleFrame, gap: model.gap)
        snap(window, from: frame, to: target, area: screen.visibleFrame)
    }

    func moveToNextScreen() {
        let screens = NSScreen.screens
        guard screens.count > 1, let (window, frame, screen) = active(), let index = screens.firstIndex(of: screen) else { return NSSound.beep() }
        let next = screens[(index + 1) % screens.count].visibleFrame
        let target = ZoneGeometry.denormalize(ZoneGeometry.normalize(frame, in: screen.visibleFrame), in: next)
        remember([Move(window: window, frame: frame)])
        WindowService.place(window, at: target, area: next)
    }

    func active() -> (WindowHandle, CGRect, NSScreen)? {
        guard let window = WindowService.focusedWindow(), WindowService.isArrangeable(window),
              let frame = WindowService.frame(of: window), let screen = WindowService.screen(for: frame) else { return nil }
        return (window, frame, screen)
    }

    // MARK: Toutes les fenêtres

    /// Fenêtres rangeables visibles, de l'avant vers l'arrière.
    private func arrangeableWindows() -> [(WindowHandle, CGRect)] {
        let own = ProcessInfo.processInfo.processIdentifier
        let visible = WindowService.visibleWindows().filter { $0.pid != own && !model.isExcluded($0.pid) }
        var byPID: [pid_t: [WindowHandle]] = [:]
        return visible.compactMap { snapshot in
            let handles = byPID[snapshot.pid] ?? WindowService.windows(of: snapshot.pid)
            byPID[snapshot.pid] = handles
            guard let handle = handles.first(where: { $0.id == snapshot.id }), WindowService.isArrangeable(handle) else { return nil }
            return (handle, snapshot.frame)
        }
    }

    /// Range les fenêtres de l'écran du pointeur, en mosaïque ou dans un quadrillage donné.
    /// S'il y a plus de fenêtres que de zones, les suivantes se placent derrière les premières.
    func arrangeAll(in quadrillage: Quadrillage? = nil) {
        guard let screen = WindowService.screen(at: NSEvent.mouseLocation) else { return }
        let windows = arrangeableWindows().filter { WindowService.screen(for: $0.1) == screen }
        guard !windows.isEmpty else { return NSSound.beep() }
        let area = screen.visibleFrame
        let zones = quadrillage.map { q in q.zones.map(q.normalizedRect) }
            ?? ZoneGeometry.automaticTiles(count: windows.count, landscape: area.width >= area.height)
        remember(windows.map { Move(window: $0.0, frame: $0.1) })
        for (index, (window, frame)) in windows.enumerated() {
            place(window, from: frame, to: ZoneGeometry.frame(for: zones[index % zones.count], in: area, gap: model.gap), area: area)
        }
    }

    func undo() {
        guard let moves = history.popLast() else { return NSSound.beep() }
        for move in moves {
            WindowService.place(move.window, at: move.frame)
            if let id = move.window.id { snapped[id] = nil }
        }
    }

    // MARK: Dispositions

    func capture(named name: String) -> Arrangement {
        Arrangement(name: name, entries: arrangeableWindows().compactMap { window, frame in
            guard let bundleID = NSRunningApplication(processIdentifier: window.pid)?.bundleIdentifier,
                  let screen = WindowService.screen(for: frame) else { return nil }
            return Arrangement.Entry(bundleID: bundleID, title: WindowService.title(of: window), screenUUID: screen.displayUUID,
                                     rect: ZoneGeometry.normalize(frame, in: screen.visibleFrame))
        })
    }

    /// Remet les fenêtres d'une disposition en place, en ouvrant les apps qui manquent.
    func restore(_ arrangement: Arrangement) {
        Task { @MainActor in
            var moves: [Move] = []
            var waiting: [String: [Arrangement.Entry]] = [:]
            for (bundleID, entries) in Dictionary(grouping: arrangement.entries, by: \.bundleID) {
                if NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty {
                    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { continue }
                    let configuration = NSWorkspace.OpenConfiguration()
                    configuration.activates = false
                    _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
                    waiting[bundleID] = entries
                } else {
                    moves += apply(entries, bundleID: bundleID)
                }
            }
            remember(moves)
            // Les apps qu'on vient d'ouvrir ont dix secondes pour afficher leurs fenêtres.
            for _ in 0..<20 where !waiting.isEmpty {
                try? await Task.sleep(for: .milliseconds(500))
                for (bundleID, entries) in waiting where !apply(entries, bundleID: bundleID).isEmpty {
                    waiting[bundleID] = nil
                }
            }
        }
    }

    private func apply(_ entries: [Arrangement.Entry], bundleID: String) -> [Move] {
        var available = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .flatMap { WindowService.windows(of: $0.processIdentifier) }
            .filter(WindowService.isArrangeable)
            .map { (window: $0, title: WindowService.title(of: $0)) }
        // D'abord les titres identiques, puis les fenêtres restantes dans l'ordre.
        var pairs: [(Arrangement.Entry, WindowHandle)] = []
        var unmatched: [Arrangement.Entry] = []
        for entry in entries {
            if let i = available.firstIndex(where: { $0.title == entry.title }) {
                pairs.append((entry, available.remove(at: i).window))
            } else {
                unmatched.append(entry)
            }
        }
        for entry in unmatched where !available.isEmpty { pairs.append((entry, available.removeFirst().window)) }

        return pairs.compactMap { entry, window in
            guard let before = WindowService.frame(of: window),
                  let screen = NSScreen.screens.first(where: { $0.displayUUID == entry.screenUUID }) ?? NSScreen.main else { return nil }
            let area = screen.visibleFrame
            WindowService.place(window, at: ZoneGeometry.denormalize(entry.rect, in: area), area: area)
            return Move(window: window, frame: before)
        }
    }
}
