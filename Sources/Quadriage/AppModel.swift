import AppKit
import QuadriageCore
import ServiceManagement

enum Activation: String, CaseIterable, Codable {
    case always, option
}

enum PaletteSize: String, CaseIterable, Codable {
    case small, medium, large
    var thumbnailWidth: CGFloat {
        switch self {
        case .small: 110
        case .medium: 150
        case .large: 200
        }
    }
}

/// Une disposition enregistrée : quelles fenêtres, où, sur quel écran.
struct Arrangement: Codable, Identifiable, Equatable {
    struct Entry: Codable, Equatable {
        var bundleID: String
        var title: String
        var screenUUID: String?
        /// Position relative à l'écran, pour survivre à un changement de résolution.
        var rect: CGRect
    }

    var id = UUID()
    var name: String
    var entries: [Entry]
}

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    @Published var quadrillages: [Quadrillage] { didSet { save(quadrillages, "quadrillages") } }
    @Published var arrangements: [Arrangement] { didSet { save(arrangements, "arrangements") } }
    @Published var shortcuts: [HotKeyAction: Shortcut] {
        didSet {
            save(shortcuts, "shortcuts")
            registerHotKeys()
        }
    }
    @Published var excludedBundleIDs: [String] { didSet { defaults.set(excludedBundleIDs, forKey: "excludedBundleIDs") } }
    @Published var zonesEnabled: Bool { didSet { defaults.set(zonesEnabled, forKey: "zonesEnabled") } }
    @Published var restoresSize: Bool { didSet { defaults.set(restoresSize, forKey: "restoresSize") } }
    @Published var gap: Double { didSet { defaults.set(gap, forKey: "gap") } }
    @Published var activation: Activation { didSet { defaults.set(activation.rawValue, forKey: "activation") } }
    @Published var palettePosition: PalettePosition { didSet { defaults.set(palettePosition.rawValue, forKey: "palettePosition") } }
    @Published var paletteSize: PaletteSize { didSet { defaults.set(paletteSize.rawValue, forKey: "paletteSize") } }

    @Published private(set) var refusedShortcuts: Set<HotKeyAction> = []
    @Published private(set) var isTrusted = WindowService.isTrusted
    @Published private(set) var loginStatus = SMAppService.mainApp.status
    @Published private(set) var loginError: String?

    var enabledQuadrillages: [Quadrillage] { quadrillages.filter(\.isEnabled) }

    private let defaults = UserDefaults.standard

    private init() {
        let d = UserDefaults.standard
        d.register(defaults: ["zonesEnabled": true, "restoresSize": true, "gap": 0.0])

        func load<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
            guard let data = d.data(forKey: key) else { return nil }
            if let value = try? JSONDecoder().decode(type, from: data) { return value }
            // Illisible : on en garde une copie avant que les valeurs par défaut ne l'écrasent.
            d.set(data, forKey: key + ".illisible")
            return nil
        }

        quadrillages = load([Quadrillage].self, "quadrillages")?.filter(\.isValid) ?? Quadrillage.defaults
        arrangements = load([Arrangement].self, "arrangements") ?? []
        shortcuts = load([HotKeyAction: Shortcut].self, "shortcuts")
            ?? Dictionary(uniqueKeysWithValues: HotKeyAction.allCases.compactMap { a in a.defaultShortcut.map { (a, $0) } })
        excludedBundleIDs = d.stringArray(forKey: "excludedBundleIDs") ?? []
        zonesEnabled = d.bool(forKey: "zonesEnabled")
        restoresSize = d.bool(forKey: "restoresSize")
        gap = d.double(forKey: "gap")
        activation = d.string(forKey: "activation").flatMap(Activation.init) ?? .always
        palettePosition = d.string(forKey: "palettePosition").flatMap(PalettePosition.init) ?? .top
        paletteSize = d.string(forKey: "paletteSize").flatMap(PaletteSize.init) ?? .medium
    }

    private func save<T: Encodable>(_ value: T, _ key: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        defaults.set(data, forKey: key)
    }

    func registerHotKeys() {
        refusedShortcuts = HotKeyCenter.shared.register(shortcuts)
    }

    func resetShortcuts() {
        shortcuts = Dictionary(uniqueKeysWithValues: HotKeyAction.allCases.compactMap { a in a.defaultShortcut.map { (a, $0) } })
    }

    /// Relit les états qui changent hors de l'app, dans Réglages Système.
    func refreshSystemState() {
        let trusted = WindowService.isTrusted
        if trusted != isTrusted { isTrusted = trusted }
        let status = SMAppService.mainApp.status
        if status != loginStatus { loginStatus = status }
    }

    var opensAtLogin: Bool { loginStatus == .enabled || loginStatus == .requiresApproval }

    func setOpensAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = error.localizedDescription
        }
        loginStatus = SMAppService.mainApp.status
    }

    func isExcluded(_ pid: pid_t) -> Bool {
        guard !excludedBundleIDs.isEmpty, let id = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier else { return false }
        return excludedBundleIDs.contains(id)
    }
}
