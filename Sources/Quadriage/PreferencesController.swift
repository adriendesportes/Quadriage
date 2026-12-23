import AppKit
import SwiftUI

enum PreferencesTab: Int, CaseIterable {
    case general, quadrillages, arrangements, shortcuts

    var title: String {
        switch self {
        case .general: "Général"
        case .quadrillages: "Quadrillages"
        case .arrangements: "Dispositions"
        case .shortcuts: "Raccourcis"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .quadrillages: "rectangle.split.2x2"
        case .arrangements: "macwindow.on.rectangle"
        case .shortcuts: "keyboard"
        }
    }
}

@MainActor
final class PreferencesController: NSObject, NSWindowDelegate {
    static let size = CGSize(width: 780, height: 540)

    private let model: AppModel
    private let saveArrangement: () -> Void
    private let restoreArrangement: (Arrangement) -> Void
    private var window: NSWindow?
    private var tabs: NSTabViewController?

    init(model: AppModel, saveArrangement: @escaping () -> Void, restoreArrangement: @escaping (Arrangement) -> Void) {
        self.model = model
        self.saveArrangement = saveArrangement
        self.restoreArrangement = restoreArrangement
    }

    static func view(for tab: PreferencesTab, model: AppModel, save: @escaping () -> Void = {}, restore: @escaping (Arrangement) -> Void = { _ in }) -> AnyView {
        let content: AnyView = switch tab {
        case .general: AnyView(GeneralView())
        case .quadrillages: AnyView(QuadrillagesView())
        case .arrangements: AnyView(ArrangementsView(save: save, restore: restore))
        case .shortcuts: AnyView(ShortcutsView())
        }
        return AnyView(content.environmentObject(model).frame(width: size.width, height: size.height))
    }

    func show(_ tab: PreferencesTab? = nil) {
        if window == nil { build() }
        if let tab { tabs?.selectedTabViewItemIndex = tab.rawValue }
        // L'app n'apparaît dans le Dock que pendant que ses réglages sont ouverts.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private func build() {
        let controller = NSTabViewController()
        controller.tabStyle = .toolbar
        for tab in PreferencesTab.allCases {
            let host = NSHostingController(rootView: Self.view(for: tab, model: model, save: saveArrangement, restore: restoreArrangement))
            host.title = tab.title
            host.preferredContentSize = Self.size
            let item = NSTabViewItem(viewController: host)
            item.label = tab.title
            item.image = NSImage(systemSymbolName: tab.symbol, accessibilityDescription: tab.title)
            controller.addTabViewItem(item)
        }
        let window = NSWindow(contentViewController: controller)
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.toolbarStyle = .preference
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.setContentSize(Self.size)
        window.center()
        self.window = window
        tabs = controller
    }

    func windowWillClose(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }
}
