import AppKit
import Combine
import QuadriageCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let model = AppModel.shared
    private let overlay = Overlay()
    private lazy var arranger = Arranger(model: model)
    private lazy var drag = DragController(model: model, overlay: overlay, arranger: arranger)
    private lazy var preferences = PreferencesController(model: model, saveArrangement: { [weak self] in self?.saveArrangement() },
                                                         restoreArrangement: { [weak self] in self?.arranger.restore($0) })
    private var statusItem: NSStatusItem?
    private var subscriptions = Set<AnyCancellable>()
    private var clickMonitors: [Any] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        WindowService.configureTimeout()
        NSApp.mainMenu = makeMainMenu()

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = Self.statusImage()
        item.button?.toolTip = "Quadriage"
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        item.menu = menu
        statusItem = item

        HotKeyCenter.shared.handler = { [weak self] in self?.perform($0) }
        model.registerHotKeys()

        model.$isTrusted.removeDuplicates().sink { [weak self] trusted in
            if trusted { self?.drag.start() } else { self?.drag.stop() }
        }.store(in: &subscriptions)
        model.$zonesEnabled.sink { [weak self] in self?.statusItem?.button?.appearsDisabled = !$0 }.store(in: &subscriptions)

        // L'autorisation s'accorde (ou se retire) dans Réglages Système, sans nous prévenir.
        let timer = Timer(timeInterval: 2, repeats: true) { _ in
            MainActor.assumeIsolated { AppModel.shared.refreshSystemState() }
        }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)

        let launchedBefore = UserDefaults.standard.bool(forKey: "launchedBefore")
        UserDefaults.standard.set(true, forKey: "launchedBefore")
        if !launchedBefore || !model.isTrusted { preferences.show(.general) }
    }

    /// Rouvrir l'app depuis le Finder, Spotlight ou le dossier Applications affiche les réglages.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        preferences.show()
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    // MARK: Actions

    private func perform(_ action: HotKeyAction) {
        guard model.isTrusted else { return preferences.show(.general) }
        switch action {
        case .palette: chooseZone()
        case .arrange: arranger.arrangeAll()
        case .maximize: arranger.maximize()
        case .nextScreen: arranger.moveToNextScreen()
        case .undo: arranger.undo()
        }
    }

    private func chooseZone() {
        if overlay.isVisible { return endChoice() }
        guard !model.enabledQuadrillages.isEmpty else { return preferences.show(.quadrillages) }
        guard let (window, frame, screen) = arranger.active() else { return NSSound.beep() }
        overlay.choose(on: screen, pointer: CGPoint(x: frame.midX, y: frame.midY), model: model) { [weak self] choice in
            guard let self else { return }
            let target = choice == nil ? nil : overlay.target
            endChoice()
            if let target { arranger.snap(window, from: frame, to: target.frame, area: target.area) }
        }
        // À la souris : survol pour voir l'aperçu, clic pour placer, clic ailleurs pour annuler.
        let local = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDown]) { [weak self] event in
            guard let self else { return event }
            overlay.track(NSEvent.mouseLocation, extending: false, model: model)
            if event.type == .leftMouseDown {
                let target = overlay.target
                endChoice()
                if let target { arranger.snap(window, from: frame, to: target.frame, area: target.area) }
                return nil
            }
            return event
        }
        let outside = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.endChoice() }
        }
        let hover = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.overlay.track(NSEvent.mouseLocation, extending: false, model: self.model)
            }
        }
        clickMonitors = [local, outside, hover].compactMap { $0 }
    }

    private func endChoice() {
        clickMonitors.forEach(NSEvent.removeMonitor)
        clickMonitors = []
        overlay.hide()
    }

    private func saveArrangement() {
        guard model.isTrusted else { return preferences.show(.general) }
        // On relève les positions avant d'afficher le dialogue.
        var arrangement = arranger.capture(named: "Disposition \(model.arrangements.count + 1)")
        let alert = NSAlert()
        guard !arrangement.entries.isEmpty else {
            alert.messageText = "Aucune fenêtre à enregistrer"
            alert.informativeText = "Ouvrez et placez vos fenêtres, puis recommencez."
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
            return
        }
        let count = arrangement.entries.count
        alert.messageText = "Enregistrer la disposition"
        alert.informativeText = count == 1 ? "La position d’une fenêtre sera retenue." : "Les positions de \(count) fenêtres seront retenues."
        let field = NSTextField(string: arrangement.name)
        field.frame = NSRect(x: 0, y: 0, width: 240, height: 24)
        alert.accessoryView = field
        alert.addButton(withTitle: "Enregistrer")
        alert.addButton(withTitle: "Annuler")
        alert.window.initialFirstResponder = field
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespaces)
        if !name.isEmpty { arrangement.name = name }
        model.arrangements.append(arrangement)
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        model.refreshSystemState()
        menu.removeAllItems()
        let trusted = model.isTrusted

        if !trusted {
            menu.addItem(ActionItem("Autoriser Quadriage à déplacer les fenêtres…") { [weak self] in self?.preferences.show(.general) })
            menu.addItem(.separator())
        }

        menu.addItem(ActionItem("Afficher les zones au glisser", isOn: model.zonesEnabled) { [model] in model.zonesEnabled.toggle() })
        menu.addItem(.separator())

        menu.addItem(hotKeyItem(.palette, enabled: trusted, suffix: "…"))
        menu.addItem(hotKeyItem(.maximize, enabled: trusted))
        if NSScreen.screens.count > 1 { menu.addItem(hotKeyItem(.nextScreen, enabled: trusted)) }
        menu.addItem(.separator())

        menu.addItem(hotKeyItem(.arrange, enabled: trusted))
        let into = NSMenu()
        into.autoenablesItems = false
        for q in model.quadrillages {
            into.addItem(ActionItem(q.name, enabled: trusted) { [weak self] in self?.arranger.arrangeAll(in: q) })
        }
        let intoItem = NSMenuItem(title: "Ranger dans un quadrillage", action: nil, keyEquivalent: "")
        intoItem.submenu = into
        intoItem.isEnabled = trusted && !model.quadrillages.isEmpty
        menu.addItem(intoItem)
        menu.addItem(hotKeyItem(.undo, enabled: trusted && arranger.canUndo))
        menu.addItem(.separator())

        let saved = NSMenu()
        saved.autoenablesItems = false
        for a in model.arrangements {
            saved.addItem(ActionItem(a.name, enabled: trusted) { [weak self] in self?.arranger.restore(a) })
        }
        if !model.arrangements.isEmpty { saved.addItem(.separator()) }
        saved.addItem(ActionItem("Enregistrer la disposition actuelle…", enabled: trusted) { [weak self] in self?.saveArrangement() })
        let savedItem = NSMenuItem(title: "Dispositions", action: nil, keyEquivalent: "")
        savedItem.submenu = saved
        menu.addItem(savedItem)
        menu.addItem(.separator())

        menu.addItem(ActionItem("Ouvrir au démarrage du Mac", isOn: model.opensAtLogin) { [weak self] in
            guard let self else { return }
            model.setOpensAtLogin(!model.opensAtLogin)
            if model.loginError != nil || model.loginStatus == .requiresApproval { preferences.show(.general) }
        })
        menu.addItem(ActionItem("Réglages…", key: ",") { [weak self] in self?.preferences.show() })
        menu.addItem(ActionItem("Quitter Quadriage", key: "q") { NSApp.terminate(nil) })
    }

    private func hotKeyItem(_ action: HotKeyAction, enabled: Bool, suffix: String = "") -> NSMenuItem {
        let item = ActionItem(action.title + suffix, enabled: enabled) { [weak self] in
            // Le menu doit être refermé avant de lire la fenêtre active.
            DispatchQueue.main.async { self?.perform(action) }
        }
        if let shortcut = model.shortcuts[action] {
            item.badge = NSMenuItemBadge(string: shortcut.display)
        }
        return item
    }

    private func makeMainMenu() -> NSMenu {
        func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
            let menu = NSMenu(title: title)
            items.forEach(menu.addItem)
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.submenu = menu
            return item
        }
        let main = NSMenu()
        main.addItem(submenu("Quadriage", [
            NSMenuItem(title: "À propos de Quadriage", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: ""),
            .separator(),
            ActionItem("Réglages…", key: ",") { [weak self] in self?.preferences.show() },
            .separator(),
            NSMenuItem(title: "Masquer Quadriage", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h"),
            NSMenuItem(title: "Quitter Quadriage", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"),
        ]))
        main.addItem(submenu("Édition", [
            NSMenuItem(title: "Annuler", action: Selector(("undo:")), keyEquivalent: "z"),
            .separator(),
            NSMenuItem(title: "Couper", action: #selector(NSText.cut(_:)), keyEquivalent: "x"),
            NSMenuItem(title: "Copier", action: #selector(NSText.copy(_:)), keyEquivalent: "c"),
            NSMenuItem(title: "Coller", action: #selector(NSText.paste(_:)), keyEquivalent: "v"),
            NSMenuItem(title: "Tout sélectionner", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"),
        ]))
        main.addItem(submenu("Fenêtre", [
            NSMenuItem(title: "Fermer", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"),
            NSMenuItem(title: "Placer dans le Dock", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m"),
        ]))
        return main
    }

    static func statusImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            NSColor.black.set()
            let frame = NSRect(x: 2, y: 3, width: 14, height: 12)
            let outline = NSBezierPath(roundedRect: frame, xRadius: 2.5, yRadius: 2.5)
            outline.lineWidth = 1.5
            outline.stroke()
            let lines = NSBezierPath()
            lines.move(to: NSPoint(x: 9, y: 3)); lines.line(to: NSPoint(x: 9, y: 15))
            lines.move(to: NSPoint(x: 2, y: 9)); lines.line(to: NSPoint(x: 16, y: 9))
            lines.lineWidth = 1.2
            lines.stroke()
            outline.addClip()
            NSBezierPath(rect: NSRect(x: 9, y: 3, width: 7, height: 6)).fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Quadriage"
        return image
    }
}

/// Élément de menu qui exécute une fermeture.
final class ActionItem: NSMenuItem {
    private let handler: @MainActor () -> Void

    init(_ title: String, key: String = "", enabled: Bool = true, isOn: Bool = false, handler: @escaping @MainActor () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: key)
        target = self
        isEnabled = enabled
        state = isOn ? .on : .off
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError("init(coder:) non utilisé") }

    @objc private func run() { MainActor.assumeIsolated { handler() } }
}
