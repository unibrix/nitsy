#if DEBUG
import AppKit
import NitsyCore

/// Developer aids in debug builds. Each runs instead of the app when its flag is on the command line, then exits:
///
/// - `--render-previews DIR` draws the menu and Settings offscreen to PNGs (see PreviewRenderer).
/// - `--render-website DIR` draws the screenshots nitsy.app shows, light and dark (`website/tools/render_screens.sh`).
/// - `--capture-popups DIR` shows each brightness popup on the main display and captures it, for nitsy.app (see
///   PopupCapture). Visible on screen for about ten seconds; the brightness does not change. With `--variants` it
///   also captures the banner with the percentage and Nitsy's own bezel, a few seconds more.
/// - `--show-osd LEVELS [STYLE]` shows the brightness popup on the main display. LEVELS are comma-separated and shown
///   0.3 s apart, like a held key; an empty one is a pause, so `0.2,0.25,0.3,,,,,,,,,,0.4` holds, waits for the popup
///   to go, then shows it again. STYLE is a `PopupStyle` raw value (`systemBanner`, `classic`), else the saved one.
///   With `--percent` the popup shows the number, else as saved.
@MainActor
enum DeveloperCommands {
    static func runIfRequested() {
        let arguments = CommandLine.arguments
        func value(after flag: String, offset: Int = 1) -> String? {
            guard let index = arguments.firstIndex(of: flag), arguments.count > index + offset else { return nil }
            return arguments[index + offset]
        }
        if arguments.contains("--render-previews") {
            PreviewRenderer.renderAll(to: URL(fileURLWithPath: value(after: "--render-previews") ?? "previews"))
            exit(0)
        }
        if arguments.contains("--render-website") {
            PreviewRenderer.renderWebsite(to: URL(fileURLWithPath: value(after: "--render-website") ?? "website-screens"))
            exit(0)
        }
        if arguments.contains("--capture-popups") {
            PopupCapture.run(to: URL(fileURLWithPath: value(after: "--capture-popups") ?? "website-popups"),
                             variants: arguments.contains("--variants"))
            exit(0)
        }
        if let levels = value(after: "--show-osd") {
            showPopup(levels: levels, style: value(after: "--show-osd", offset: 2).flatMap { $0.hasPrefix("--") ? nil : $0 },
                      percent: arguments.contains("--percent"))
            exit(0)
        }
    }

    private static func showPopup(levels: String, style: String?, percent: Bool) {
        // This runs before SwiftUI creates the application, and the popups need one (windows, the open-menu check).
        NSApplication.shared.setActivationPolicy(.accessory)
        let popups = BrightnessPopups()
        let saved = Preferences(defaults: .standard)
        popups.style = style.flatMap(PopupStyle.init(rawValue:)) ?? saved.popupStyle
        popups.showsPercent = percent || saved.popupShowsPercent
        print("popup style \(popups.style.rawValue)\(popups.showsPercent ? ", with the percentage" : "")")
        for level in levels.split(separator: ",", omittingEmptySubsequences: false).map({ Double($0) }) {
            if let level { popups.show(level, on: CGMainDisplayID()) }
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        }
        RunLoop.main.run(until: Date().addingTimeInterval(3))
    }
}
#endif
