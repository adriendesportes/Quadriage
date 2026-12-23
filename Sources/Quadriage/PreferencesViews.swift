import AppKit
import QuadriageCore
import SwiftUI
import UniformTypeIdentifiers

// MARK: Général

struct GeneralView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Form {
            if !model.isTrusted { permission }

            Section {
                Toggle("Afficher les zones quand je déplace une fenêtre", isOn: $model.zonesEnabled)
                Picker("Les faire apparaître", selection: $model.activation) {
                    Text("À chaque déplacement").tag(Activation.always)
                    Text("En maintenant ⌥ Option").tag(Activation.option)
                }
                .disabled(!model.zonesEnabled)
                Picker("Emplacement", selection: $model.palettePosition) {
                    Text("En haut de l’écran").tag(PalettePosition.top)
                    Text("En bas de l’écran").tag(PalettePosition.bottom)
                    Text("Près du pointeur").tag(PalettePosition.pointer)
                }
                Picker("Taille des miniatures", selection: $model.paletteSize) {
                    Text("Petite").tag(PaletteSize.small)
                    Text("Moyenne").tag(PaletteSize.medium)
                    Text("Grande").tag(PaletteSize.large)
                }
            } header: {
                Text("Glisser-déposer")
            } footer: {
                Text("Pendant le glisser, maintenez ⇧ Majuscule pour couvrir plusieurs zones. Échap masque les zones.")
                    .foregroundStyle(.secondary)
            }

            Section("Fenêtres") {
                LabeledContent("Espace entre les fenêtres") {
                    HStack {
                        Slider(value: $model.gap, in: 0...32, step: 2).frame(width: 180).labelsHidden()
                        Text("\(Int(model.gap)) pt").monospacedDigit().frame(width: 40, alignment: .trailing)
                    }
                }
                Toggle("Rendre sa taille d’origine à une fenêtre sortie de sa zone", isOn: $model.restoresSize)
            }

            Section("Démarrage") {
                Toggle("Ouvrir Quadriage au démarrage du Mac", isOn: Binding(get: { model.opensAtLogin }, set: model.setOpensAtLogin))
                if model.loginStatus == .requiresApproval {
                    LabeledContent("macOS attend votre accord dans Réglages Système.") {
                        Button("Ouvrir les réglages") { openSettings("com.apple.LoginItems-Settings.extension") }
                    }
                }
                if let error = model.loginError {
                    Text("Le réglage n’a pas pu être modifié : \(error)").foregroundStyle(.red)
                }
            }

            Section {
                ForEach(model.excludedBundleIDs, id: \.self) { id in
                    let app = AppInfo(bundleID: id)
                    HStack {
                        Image(nsImage: app.icon).resizable().frame(width: 20, height: 20)
                        Text(app.name)
                        Spacer()
                        Button("Retirer", systemImage: "minus.circle") { model.excludedBundleIDs.removeAll { $0 == id } }
                            .labelStyle(.iconOnly).buttonStyle(.borderless).help("Retirer \(app.name)")
                    }
                }
                Button("Ajouter une app…", action: addExclusion)
            } header: {
                Text("Apps ignorées")
            } footer: {
                Text("Quadriage ne touche pas aux fenêtres de ces apps.").foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var permission: some View {
        Section {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "hand.raised.fill").font(.title).foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Autorisez Quadriage à déplacer vos fenêtres").font(.headline)
                    Text("Cliquez sur Autoriser, puis activez Quadriage dans la liste Accessibilité de Réglages Système. Les zones fonctionneront aussitôt.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Button("Autoriser…") { WindowService.requestTrust() }.buttonStyle(.borderedProminent)
                        Button("Ouvrir Réglages Système") { openSettings("com.apple.preference.security?Privacy_Accessibility") }
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func openSettings(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:\(pane)") { NSWorkspace.shared.open(url) }
    }

    private func addExclusion() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.prompt = "Ignorer"
        guard panel.runModal() == .OK else { return }
        for id in panel.urls.compactMap({ Bundle(url: $0)?.bundleIdentifier }) where !model.excludedBundleIDs.contains(id) {
            model.excludedBundleIDs.append(id)
        }
    }
}

struct AppInfo {
    let name: String
    let icon: NSImage

    @MainActor init(bundleID: String) {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            name = FileManager.default.displayName(atPath: url.path)
            icon = NSWorkspace.shared.icon(forFile: url.path)
        } else {
            name = bundleID
            icon = NSWorkspace.shared.icon(for: .application)
        }
    }
}

// MARK: Dispositions

struct ArrangementsView: View {
    @EnvironmentObject private var model: AppModel
    let save: () -> Void
    let restore: (Arrangement) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Une disposition retient la place de toutes vos fenêtres visibles, écran par écran. La rappeler remet tout en ordre et ouvre les apps qui manquent.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if model.arrangements.isEmpty {
                ContentUnavailableView("Aucune disposition", systemImage: "macwindow.on.rectangle",
                                       description: Text("Placez vos fenêtres comme vous aimez travailler, puis enregistrez."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach($model.arrangements) { $item in
                        HStack(spacing: 12) {
                            ArrangementThumbnail(arrangement: item).frame(width: 72, height: 46)
                            VStack(alignment: .leading, spacing: 4) {
                                TextField("Nom", text: $item.name).textFieldStyle(.plain).font(.headline)
                                Text(summary(item)).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            Button("Rappeler") { restore(item) }.disabled(!model.isTrusted)
                            Button("Supprimer", systemImage: "trash") { delete(item) }
                                .labelStyle(.iconOnly).buttonStyle(.borderless).help("Supprimer « \(item.name) »")
                        }
                        .padding(.vertical, 6)
                    }
                    .onMove { model.arrangements.move(fromOffsets: $0, toOffset: $1) }
                }
                .listStyle(.bordered)
            }
            Button("Enregistrer la disposition actuelle…", action: save)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func summary(_ a: Arrangement) -> String {
        var seen = Set<String>()
        return a.entries.map(\.bundleID).filter { seen.insert($0).inserted }.map { AppInfo(bundleID: $0).name }.joined(separator: ", ")
    }

    private func delete(_ item: Arrangement) {
        let alert = NSAlert()
        alert.messageText = "Supprimer « \(item.name) » ?"
        alert.informativeText = "Vos fenêtres ne bougent pas. La disposition ne pourra pas être récupérée."
        alert.addButton(withTitle: "Supprimer").hasDestructiveAction = true
        alert.addButton(withTitle: "Annuler")
        if alert.runModal() == .alertFirstButtonReturn { model.arrangements.removeAll { $0.id == item.id } }
    }
}

private struct ArrangementThumbnail: View {
    let arrangement: Arrangement

    var body: some View {
        Canvas { context, size in
            // Un cadre par écran, côte à côte.
            var screens: [String?] = []
            for e in arrangement.entries where !screens.contains(e.screenUUID) { screens.append(e.screenUUID) }
            let width = size.width / CGFloat(max(screens.count, 1))
            for (i, screen) in screens.enumerated() {
                let area = CGRect(x: CGFloat(i) * width, y: 0, width: width, height: size.height).insetBy(dx: 1, dy: 1)
                context.fill(Path(roundedRect: area, cornerRadius: 4), with: .color(.primary.opacity(0.08)))
                var clipped = context
                clipped.clip(to: Path(roundedRect: area, cornerRadius: 4))
                for e in arrangement.entries.reversed() where e.screenUUID == screen {
                    let r = CGRect(x: area.minX + e.rect.minX * area.width, y: area.minY + e.rect.minY * area.height,
                                   width: e.rect.width * area.width, height: e.rect.height * area.height).insetBy(dx: 0.75, dy: 0.75)
                    let path = Path(roundedRect: r, cornerRadius: 2)
                    clipped.fill(path, with: .color(.accentColor.opacity(0.35)))
                    clipped.stroke(path, with: .color(.accentColor), lineWidth: 1)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: Raccourcis

struct ShortcutsView: View {
    @EnvironmentObject private var model: AppModel
    @LocalState private var message: String? = nil

    var body: some View {
        Form {
            Section {
                ForEach(HotKeyAction.allCases) { action in
                    LabeledContent {
                        HStack(spacing: 6) {
                            ShortcutRecorder(shortcut: model.shortcuts[action], label: action.title) { set($0, for: action) }
                                .frame(width: 130, height: 24)
                            Button("Effacer", systemImage: "xmark.circle.fill") { model.shortcuts[action] = nil }
                                .labelStyle(.iconOnly).buttonStyle(.borderless).foregroundStyle(.secondary)
                                .opacity(model.shortcuts[action] == nil ? 0 : 1).disabled(model.shortcuts[action] == nil)
                                .help("Effacer le raccourci")
                        }
                    } label: {
                        Text(action.title)
                        Text(model.refusedShortcuts.contains(action) ? "Déjà utilisé par une autre app : choisissez une autre combinaison." : action.detail)
                            .foregroundStyle(model.refusedShortcuts.contains(action) ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                    }
                }
            } footer: {
                Text(message ?? "Cliquez sur un raccourci, puis tapez la nouvelle combinaison.")
                    .foregroundStyle(message == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.red))
            }
            Section {
                Button("Rétablir les raccourcis d’origine") {
                    model.resetShortcuts()
                    message = nil
                }
            }
        }
        .formStyle(.grouped)
    }

    private func set(_ shortcut: Shortcut, for action: HotKeyAction) {
        if let other = model.shortcuts.first(where: { $0.key != action && $0.value == shortcut })?.key {
            message = "\(shortcut.display) sert déjà à « \(other.title) »."
            return
        }
        message = nil
        model.shortcuts[action] = shortcut
    }
}

private struct ShortcutRecorder: NSViewRepresentable {
    let shortcut: Shortcut?
    let label: String
    let onRecord: (Shortcut) -> Void

    func makeNSView(context: Context) -> RecorderButton { RecorderButton() }

    func updateNSView(_ view: RecorderButton, context: Context) {
        view.shortcut = shortcut
        view.onRecord = onRecord
        view.setAccessibilityLabel("Raccourci pour \(label)")
    }

    final class RecorderButton: NSButton {
        var shortcut: Shortcut? { didSet { refresh() } }
        var onRecord: ((Shortcut) -> Void)?
        private var monitor: Any?

        init() {
            super.init(frame: .zero)
            bezelStyle = .rounded
            target = self
            action = #selector(toggle)
            refresh()
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) non utilisé") }

        private func refresh() {
            title = monitor != nil ? "Tapez…" : shortcut?.display ?? "Aucun"
        }

        @objc private func toggle() { monitor == nil ? startRecording() : stopRecording() }

        private func startRecording() {
            // Sinon le raccourci actuel se déclencherait au lieu d'être saisi.
            HotKeyCenter.shared.unregisterAll()
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown]) { [weak self] event in
                guard let self else { return event }
                if event.type == .leftMouseDown {
                    let inside = event.window === window && bounds.contains(convert(event.locationInWindow, from: nil))
                    if !inside { stopRecording() }
                    return event
                }
                let flags = event.modifierFlags.intersection(Shortcut.relevantModifiers)
                if event.keyCode == 53, flags.isEmpty {
                    stopRecording()
                } else if !flags.isDisjoint(with: [.control, .option, .command]) {
                    stopRecording()
                    onRecord?(Shortcut(keyCode: UInt32(event.keyCode), modifiers: flags.rawValue))
                } else {
                    NSSound.beep()
                }
                return nil
            }
            refresh()
        }

        private func stopRecording() {
            guard let monitor else { return }
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
            refresh()
            AppModel.shared.registerHotKeys()
        }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            if newWindow == nil { stopRecording() }
        }
    }
}
