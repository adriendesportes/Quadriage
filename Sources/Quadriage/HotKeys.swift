import AppKit
import Carbon.HIToolbox

enum HotKeyAction: String, CaseIterable, Codable, Identifiable {
    case palette, arrange, maximize, nextScreen, undo

    var id: String { rawValue }

    var title: String {
        switch self {
        case .palette: "Placer la fenêtre active"
        case .arrange: "Ranger toutes les fenêtres"
        case .maximize: "Remplir l’écran"
        case .nextScreen: "Envoyer sur l’écran suivant"
        case .undo: "Annuler le dernier rangement"
        }
    }

    var detail: String {
        switch self {
        case .palette: "Affiche les quadrillages ; une touche suffit pour choisir la zone."
        case .arrange: "Répartit les fenêtres de l’écran en mosaïque."
        case .maximize: "Agrandit la fenêtre sans passer en plein écran."
        case .nextScreen: "Garde la même position relative."
        case .undo: "Remet les fenêtres où elles étaient."
        }
    }

    var defaultShortcut: Shortcut? {
        let mods = NSEvent.ModifierFlags([.control, .option]).rawValue
        switch self {
        case .palette: return KeyNames.code(for: "g").map { Shortcut(keyCode: $0, modifiers: mods) }
        case .arrange: return KeyNames.code(for: "r").map { Shortcut(keyCode: $0, modifiers: mods) }
        case .undo: return KeyNames.code(for: "z").map { Shortcut(keyCode: $0, modifiers: mods) }
        case .maximize: return Shortcut(keyCode: UInt32(kVK_Return), modifiers: mods)
        case .nextScreen: return Shortcut(keyCode: UInt32(kVK_RightArrow), modifiers: mods)
        }
    }
}

struct Shortcut: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt

    static let relevantModifiers: NSEvent.ModifierFlags = [.control, .option, .shift, .command]
    var flags: NSEvent.ModifierFlags { NSEvent.ModifierFlags(rawValue: modifiers) }

    var display: String {
        var s = ""
        if flags.contains(.control) { s += "⌃" }
        if flags.contains(.option) { s += "⌥" }
        if flags.contains(.shift) { s += "⇧" }
        if flags.contains(.command) { s += "⌘" }
        return s + KeyNames.name(for: keyCode)
    }

    fileprivate var carbonModifiers: UInt32 {
        var m = 0
        if flags.contains(.control) { m |= controlKey }
        if flags.contains(.option) { m |= optionKey }
        if flags.contains(.shift) { m |= shiftKey }
        if flags.contains(.command) { m |= cmdKey }
        return UInt32(m)
    }
}

/// Noms des touches selon la disposition active du clavier (AZERTY compris).
enum KeyNames {
    private static let special: [Int: String] = [
        kVK_Return: "↩", kVK_Tab: "⇥", kVK_Space: "Espace", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦", kVK_Escape: "⎋",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟", kVK_ANSI_KeypadEnter: "⌤",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
    ]

    /// Rangée des chiffres : en AZERTY, ces touches donnent « & é " » sans majuscule.
    static let digitRow = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]

    static func name(for code: UInt32) -> String {
        if let s = special[Int(code)] { return s }
        if let i = digitRow.firstIndex(of: Int(code)) { return "\(i + 1)" }
        return character(for: code)?.uppercased() ?? "Touche \(code)"
    }

    static func code(for character: String) -> UInt32? {
        (0..<UInt32(50)).first { self.character(for: $0) == character }
    }

    private static func character(for code: UInt32) -> String? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data
        var dead: UInt32 = 0, length = 0
        var chars = [UniChar](repeating: 0, count: 4)
        let status = data.withUnsafeBytes { raw -> OSStatus in
            guard let layout = raw.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return -1 }
            return UCKeyTranslate(layout, UInt16(code), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                                  OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, chars.count, &length, &chars)
        }
        guard status == noErr, length > 0 else { return nil }
        let s = String(utf16CodeUnits: chars, count: length)
        return s.trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters)).isEmpty ? nil : s
    }
}

@MainActor
final class HotKeyCenter {
    static let shared = HotKeyCenter()
    var handler: ((HotKeyAction) -> Void)?

    private var references: [EventHotKeyRef] = []
    private var installed = false
    private let signature: OSType = 0x51445247 // « QDRG »

    /// Enregistre les raccourcis et renvoie ceux que macOS a refusés.
    @discardableResult
    func register(_ shortcuts: [HotKeyAction: Shortcut]) -> Set<HotKeyAction> {
        installHandler()
        unregisterAll()
        var refused = Set<HotKeyAction>()
        for (index, action) in HotKeyAction.allCases.enumerated() {
            guard let shortcut = shortcuts[action] else { continue }
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(shortcut.keyCode, shortcut.carbonModifiers,
                                             EventHotKeyID(signature: signature, id: UInt32(index)),
                                             GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref { references.append(ref) } else { refused.insert(action) }
        }
        return refused
    }

    func unregisterAll() {
        references.forEach { UnregisterEventHotKey($0) }
        references = []
    }

    private func installHandler() {
        guard !installed else { return }
        installed = true
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                           nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard status == noErr, Int(id.id) < HotKeyAction.allCases.count else { return OSStatus(eventNotHandledErr) }
            let action = HotKeyAction.allCases[Int(id.id)]
            MainActor.assumeIsolated { HotKeyCenter.shared.handler?(action) }
            return noErr
        }, 1, &type, nil, nil)
    }
}
