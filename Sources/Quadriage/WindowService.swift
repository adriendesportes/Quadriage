import AppKit
import ApplicationServices
import QuadriageCore

/// Une fenêtre vue par le serveur de fenêtres. Lisible sans interroger l'app concernée.
struct WindowSnapshot {
    let id: CGWindowID
    let pid: pid_t
    /// Coordonnées Cocoa.
    let frame: CGRect
}

/// Une fenêtre qu'on peut déplacer, via l'accessibilité.
struct WindowHandle {
    let element: AXUIElement
    let pid: pid_t
    let id: CGWindowID?
}

@MainActor
enum WindowService {
    static var isTrusted: Bool { AXIsProcessTrusted() }

    static func requestTrust() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    /// Évite qu'une app bloquée ne fige Quadriage.
    static func configureTimeout() {
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.5)
    }

    static var primaryHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }

    static func screen(at point: CGPoint) -> NSScreen? {
        NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) } ?? NSScreen.main
    }

    static func screen(for frame: CGRect) -> NSScreen? {
        func overlap(_ s: NSScreen) -> CGFloat {
            let i = s.frame.intersection(frame)
            return i.isNull ? 0 : i.width * i.height
        }
        guard let best = NSScreen.screens.max(by: { overlap($0) < overlap($1) }), overlap(best) > 0 else { return NSScreen.main }
        return best
    }

    // MARK: Serveur de fenêtres

    private static func snapshot(_ info: [String: Any]) -> WindowSnapshot? {
        guard let id = info[kCGWindowNumber as String] as? CGWindowID,
              let pid = info[kCGWindowOwnerPID as String] as? pid_t,
              let bounds = info[kCGWindowBounds as String] as? NSDictionary,
              let rect = CGRect(dictionaryRepresentation: bounds) else { return nil }
        return WindowSnapshot(id: id, pid: pid, frame: ZoneGeometry.flip(rect, primaryHeight: primaryHeight))
    }

    /// Fenêtres ordinaires visibles, de l'avant vers l'arrière.
    static func visibleWindows() -> [WindowSnapshot] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { info in
            guard info[kCGWindowLayer as String] as? Int == 0,
                  (info[kCGWindowAlpha as String] as? Double ?? 1) > 0 else { return nil }
            return snapshot(info)
        }
    }

    static func frame(of id: CGWindowID) -> CGRect? {
        var pointer = UnsafeRawPointer(bitPattern: UInt(id))
        guard let ids = CFArrayCreate(nil, &pointer, 1, nil),
              let list = CGWindowListCreateDescriptionFromArray(ids) as? [[String: Any]],
              let info = list.first else { return nil }
        return snapshot(info)?.frame
    }

    // MARK: Accessibilité

    /// Fonction système non documentée, utilisée par la plupart des gestionnaires de fenêtres
    /// pour relier un élément d'accessibilité à sa fenêtre. Si elle disparaît, on compare les cadres.
    private static let windowIDFunction: (@convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError)? = {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_AXUIElementGetWindow") else { return nil }
        return unsafeBitCast(symbol, to: (@convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError).self)
    }()

    private static func windowID(_ element: AXUIElement) -> CGWindowID? {
        var id: CGWindowID = 0
        guard let f = windowIDFunction, f(element, &id) == .success, id != 0 else { return nil }
        return id
    }

    private static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    static func windows(of pid: pid_t) -> [WindowHandle] {
        let elements = attribute(AXUIElementCreateApplication(pid), kAXWindowsAttribute) as? [AXUIElement] ?? []
        return elements.map { WindowHandle(element: $0, pid: pid, id: windowID($0)) }
    }

    static func handle(for snapshot: WindowSnapshot) -> WindowHandle? {
        let all = windows(of: snapshot.pid)
        if let exact = all.first(where: { $0.id == snapshot.id }) { return exact }
        return all.first { w in
            guard w.id == nil, let f = frame(of: w) else { return false }
            return abs(f.minX - snapshot.frame.minX) < 3 && abs(f.maxY - snapshot.frame.maxY) < 3
                && abs(f.width - snapshot.frame.width) < 3
        }
    }

    static func focusedWindow() -> WindowHandle? {
        let own = ProcessInfo.processInfo.processIdentifier
        if let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != own,
           let value = attribute(AXUIElementCreateApplication(app.processIdentifier), kAXFocusedWindowAttribute),
           CFGetTypeID(value) == AXUIElementGetTypeID() {
            let element = value as! AXUIElement
            return WindowHandle(element: element, pid: app.processIdentifier, id: windowID(element))
        }
        return visibleWindows().first { $0.pid != own }.flatMap(handle)
    }

    static func title(of window: WindowHandle) -> String {
        attribute(window.element, kAXTitleAttribute) as? String ?? ""
    }

    /// Exclut les panneaux, dialogues et fenêtres en plein écran natif.
    static func isArrangeable(_ window: WindowHandle) -> Bool {
        attribute(window.element, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole
            && attribute(window.element, "AXFullScreen") as? Bool != true
            && attribute(window.element, kAXMinimizedAttribute) as? Bool != true
    }

    static func frame(of window: WindowHandle) -> CGRect? {
        guard let p = attribute(window.element, kAXPositionAttribute), CFGetTypeID(p) == AXValueGetTypeID(),
              let s = attribute(window.element, kAXSizeAttribute), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero, size = CGSize.zero
        guard AXValueGetValue(p as! AXValue, .cgPoint, &origin), AXValueGetValue(s as! AXValue, .cgSize, &size) else { return nil }
        return ZoneGeometry.flip(CGRect(origin: origin, size: size), primaryHeight: primaryHeight)
    }

    private static func setPosition(_ window: WindowHandle, _ frame: CGRect) -> Bool {
        var origin = ZoneGeometry.flip(frame, primaryHeight: primaryHeight).origin
        guard let value = AXValueCreate(.cgPoint, &origin) else { return false }
        return AXUIElementSetAttributeValue(window.element, kAXPositionAttribute as CFString, value) == .success
    }

    private static func setSize(_ window: WindowHandle, _ size: CGSize) {
        var size = size
        guard let value = AXValueCreate(.cgSize, &size) else { return }
        AXUIElementSetAttributeValue(window.element, kAXSizeAttribute as CFString, value)
    }

    /// Place la fenêtre et renvoie son cadre réel, ou nil si l'app a refusé.
    /// `area` est l'espace disponible : une fenêtre trop grande pour sa zone y est ramenée.
    @discardableResult
    static func place(_ window: WindowHandle, at target: CGRect, area: CGRect? = nil, gap: CGFloat = 0) -> CGRect? {
        // Certaines apps animent leurs fenêtres quand ce mode est actif, ce qui fausse le résultat.
        let app = AXUIElementCreateApplication(window.pid)
        let enhanced = "AXEnhancedUserInterface" as CFString
        let wasEnhanced = attribute(app, enhanced as String) as? Bool == true
        if wasEnhanced { AXUIElementSetAttributeValue(app, enhanced, kCFBooleanFalse) }
        defer { if wasEnhanced { AXUIElementSetAttributeValue(app, enhanced, kCFBooleanTrue) } }

        // Taille, position, taille : la première passe évite que macOS bride la fenêtre
        // sur l'écran de départ, la seconde corrige une fois sur l'écran d'arrivée.
        setSize(window, target.size)
        guard setPosition(window, target) else { return nil }
        setSize(window, target.size)
        guard let actual = frame(of: window) else { return target }
        if let area, abs(actual.width - target.width) > 1 || abs(actual.height - target.height) > 1 {
            let settled = ZoneGeometry.settle(size: actual.size, target: target, area: area, gap: gap)
            _ = setPosition(window, settled)
            return settled
        }
        return actual
    }
}

extension NSScreen {
    var displayUUID: String? {
        guard let number = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
              let uuid = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, uuid) as String
    }
}
