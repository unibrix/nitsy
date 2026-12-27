#if DEBUG
import AppKit
import NitsyCore
import SwiftUI

/// Debug-only: renders the menu and settings with sample data into PNGs, offscreen, without touching any display.
@MainActor
enum PreviewRenderer {
    static func renderAll(to directory: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let aoc = DisplayModel(key: "AOC-B205-SAMPLE0000030", name: "Q24G2", displayID: 5, isMain: true, percent: 0.25,
                               maximum: 100, status: .ok, enabled: true)
        let dell = DisplayModel(key: "DEL-42A1-8Y2K9P3", name: "DELL U2723QE", displayID: 6, isMain: false, percent: 0.6,
                                maximum: 100, status: .error("I2C write failed: (iokit/common) not responding (0xe00002ed)"),
                                enabled: true)
        let reading = DisplayModel(key: "LG-5B7F-0000", name: "LG HDR 4K", displayID: 7, isMain: false, percent: nil,
                                   maximum: 100, status: .reading, enabled: true)

        let iPad = DisplayModel(key: DisplayModel.openDisplayKey("SAMPLE-1"), name: "iPad", displayID: 8, isMain: false,
                                percent: 0.4, maximum: 100, status: .ok, enabled: true, kind: .openDisplay(deviceID: "SAMPLE-1"))
        let iPadMini = DisplayModel(key: DisplayModel.openDisplayKey("SAMPLE-2"), name: "iPad mini", displayID: 9, isMain: false,
                                    percent: 0.7, maximum: 100, status: .ok, enabled: true, kind: .openDisplay(deviceID: "SAMPLE-2"))

        let cases: [(String, AppState)] = [
            ("menu-single", .preview(displays: [aoc], mode: .separate)),
            ("menu-ipads", .preview(displays: [aoc, iPad, iPadMini], mode: .separate, auto: .followingSun)),
            ("menu-separate", .preview(displays: [aoc, dell, reading], mode: .separate)),
            ("menu-unified", .preview(displays: [aoc, dell], mode: .unified)),
            ("menu-empty", .preview(displays: [], mode: .separate)),
            ("menu-safe-mode", .preview(displays: [aoc], mode: .separate, safeMode: true)),
            ("menu-needs-accessibility", .preview(displays: [aoc], mode: .separate, accessibility: false)),
            ("menu-conflict", .preview(displays: [aoc], mode: .separate, conflict: "BetterDisplay")),
            ("menu-auto", .preview(displays: [aoc, dell], mode: .separate, auto: .followingSun)),
        ]
        for (name, state) in cases {
            render(MenuContentView().environmentObject(state).environmentObject(state.preferences)
                    .environmentObject(Updater.preview()), width: 320,
                   to: directory.appendingPathComponent("\(name).png"))
        }
        let single = AppState.preview(displays: [aoc], mode: .separate)
        render(MenuContentView().environmentObject(single).environmentObject(single.preferences)
                .environmentObject(Updater.preview(pendingVersion: "0.2.0")), width: 320,
               to: directory.appendingPathComponent("menu-update-available.png"))
        let plain = AppState.preview(displays: [aoc], mode: .separate)
        plain.preferences.menuShowsPercent = false
        render(MenuContentView().environmentObject(plain).environmentObject(plain.preferences)
                .environmentObject(Updater.preview()), width: 320,
               to: directory.appendingPathComponent("menu-no-percent.png"))
        // Nitsy's own Classic bezel, with and without the number. Its material needs a screen behind it, so the
        // square comes out flat here: this shows the layout only.
        for (name, percent) in [("popup-bezel", false), ("popup-bezel-percent", true)] {
            render(FallbackHUD.previewView(fraction: 38.0 / 64, showsPercent: percent).padding(28), width: 256,
                   appearance: .darkAqua, to: directory.appendingPathComponent("\(name).png"))
        }
        // The real settings window, toolbar included, once per tab and appearance.
        let settingsState = AppState.preview(displays: [aoc], mode: .separate)
        var windows = 0
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            let window = SettingsWindowController.makeWindow(state: settingsState, updater: .preview())
            window.appearance = NSAppearance(named: appearance)
            guard let tabs = window.contentViewController as? SettingsTabViewController else { continue }
            for pane in SettingsPane.allCases {
                tabs.selectedTabViewItemIndex = pane.rawValue
                let suffix = appearance == .darkAqua ? "-dark" : ""
                renderWindow(window, to: directory.appendingPathComponent("settings-\(pane)\(suffix).png"))
                print("settings \(pane)\(suffix): window \(window.frame.size), content \(window.contentLayoutRect.size)")
                windows += 1
            }
        }
        // The rows that appear only sometimes: the Accessibility button, another brightness app, safe mode.
        let attention = AppState.preview(displays: [aoc], mode: .separate, safeMode: true, accessibility: false,
                                         conflict: "BetterDisplay", auto: .followingSun)
        let window = SettingsWindowController.makeWindow(state: attention, updater: .preview())
        window.appearance = NSAppearance(named: .aqua)
        if let tabs = window.contentViewController as? SettingsTabViewController {
            // Appearance has no such rows.
            for pane in SettingsPane.allCases where pane != .appearance {
                tabs.selectedTabViewItemIndex = pane.rawValue
                renderWindow(window, to: directory.appendingPathComponent("settings-\(pane)-attention.png"))
                windows += 1
            }
        }
        print("rendered \(cases.count + 4 + windows) previews to \(directory.path)")
    }

    /// The screenshots nitsy.app shows, light and dark: two healthy sample monitors, no error rows.
    /// `website/tools/render_screens.sh` converts them to WebP.
    static func renderWebsite(to directory: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let dell = DisplayModel(key: "DEL-42A1-8Y2K9P3", name: "DELL U2723QE", displayID: 5, isMain: true, percent: 0.55,
                                maximum: 100, status: .ok, enabled: true)
        let lg = DisplayModel(key: "GSM-7750-4H1T0", name: "LG 27UP850", displayID: 6, isMain: false, percent: 0.4,
                              maximum: 100, status: .ok, enabled: true)
        let menus: [(String, AppState)] = [
            ("menu", .preview(displays: [dell, lg], mode: .separate)),
            ("how-allow", .preview(displays: [dell], mode: .separate, accessibility: false)),
            ("how-auto", .preview(displays: [dell, lg], mode: .separate, auto: .followingSun)),
        ]
        var count = 0
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            let suffix = appearance == .darkAqua ? "dark" : "light"
            for (name, state) in menus {
                render(MenuContentView().environmentObject(state).environmentObject(state.preferences)
                        .environmentObject(Updater.preview()), width: 320, appearance: appearance,
                       to: directory.appendingPathComponent("\(name)-\(suffix).png"))
                count += 1
            }
            let window = SettingsWindowController.makeWindow(state: .preview(displays: [dell, lg], mode: .separate, auto: .followingSun),
                                                             updater: .preview())
            window.appearance = NSAppearance(named: appearance)
            (window.contentViewController as? SettingsTabViewController)?.selectedTabViewItemIndex = SettingsPane.general.rawValue
            renderWindow(window, to: directory.appendingPathComponent("how-settings-\(suffix).png"))
            count += 1
        }
        print("rendered \(count) website screens to \(directory.path)")
    }

    /// Draws a whole window, title bar and toolbar included, through its frame view.
    static func renderWindow(_ window: NSWindow, to url: URL) {
        guard let frameView = window.contentView?.superview else { return }
        frameView.layoutSubtreeIfNeeded()
        frameView.displayIfNeeded()
        guard let rep = frameView.bitmapImageRepForCachingDisplay(in: frameView.bounds) else { return }
        frameView.cacheDisplay(in: frameView.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    static func render<V: View>(_ view: V, width: CGFloat, height: CGFloat? = nil,
                                appearance: NSAppearance.Name = .aqua, to url: URL) {
        let hosting = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
        hosting.appearance = NSAppearance(named: appearance)
        let size = NSSize(width: width, height: height ?? hosting.fittingSize.height)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: appearance)
        window.contentView = hosting
        hosting.frame = NSRect(origin: .zero, size: size)
        hosting.layoutSubtreeIfNeeded()
        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return }
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
#endif
