import AppKit
import SwiftUI

/// The settings window: toolbar tabs like other Mac apps' Settings windows, each tab a SwiftUI form.
/// A plain NSWindow is reliable for an agent (LSUIElement) app on macOS 13 and later.
@MainActor
final class SettingsWindowController {
    static let shared = SettingsWindowController()
    private var window: NSWindow?

    func show(state: AppState) {
        if window == nil {
            let window = Self.makeWindow(state: state)
            window.center()
            self.window = window
        }
        if #available(macOS 14, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
        window?.makeKeyAndOrderFront(nil)
    }

    static func makeWindow(state: AppState, updater: Updater = .shared) -> NSWindow {
        let tabs = SettingsTabViewController()
        tabs.tabStyle = .toolbar
        for pane in SettingsPane.allCases {
            switch pane {
            case .general:
                tabs.addPane(String(localized: "General"), symbol: "gearshape",
                             GeneralSettings().environmentObject(state).environmentObject(state.preferences))
            case .appearance:
                tabs.addPane(String(localized: "Appearance"), symbol: "paintbrush",
                             AppearanceSettings().environmentObject(state.preferences))
            case .displays:
                tabs.addPane(String(localized: "Displays"), symbol: "display", DisplaySettings().environmentObject(state))
            case .advanced:
                tabs.addPane(String(localized: "Advanced"), symbol: "wrench.and.screwdriver",
                             AdvancedSettings().environmentObject(state).environmentObject(updater))
            }
        }
        let window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.toolbarStyle = .preference
        window.isReleasedWhenClosed = false
        return window
    }
}

/// The Settings tabs, in toolbar order: a pane's raw value is its tab's index.
enum SettingsPane: Int, CaseIterable {
    case general, appearance, displays, advanced
}

/// Toolbar-style tabs. Each pane is as tall as its content, up to `maximumPaneHeight` (beyond that it scrolls), and
/// reports that size to AppKit, which sizes the window to the selected pane: when switching tabs and when a pane's
/// content grows or shrinks (a disclosure opens, a display connects), keeping the window's top edge in place.
final class SettingsTabViewController: NSTabViewController {
    static let paneWidth: CGFloat = 520
    static let maximumPaneHeight: CGFloat = 640

    func addPane<Content: View>(_ title: String, symbol: String, _ content: Content) {
        let pane = content.frame(width: Self.paneWidth).frame(maxHeight: Self.maximumPaneHeight)
        let hosting = NSHostingController(rootView: pane)
        hosting.sizingOptions = [.preferredContentSize]
        hosting.title = title
        let item = NSTabViewItem(viewController: hosting)
        item.label = title
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        addTabViewItem(item)
    }
}
