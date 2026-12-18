import AppKit
import NitsyCore
import SwiftUI

/// Knows where Nitsy's menu bar icon really is, and puts the menu window under it when the system did not.
///
/// The menu is a SwiftUI `MenuBarExtra`, which hangs its window from the frame AppKit reports for the icon. That frame
/// can be wrong on macOS 27 with more than one menu bar (see `MenuBarIconPlace`), and then the menu opens at the top
/// right of the screen. This keeps the last frame that could be right for each screen, and moves the menu window while
/// it is still hidden, so it never shows in the wrong place.
@MainActor
final class MenuBarIcon: NSObject {
    static let shared = MenuBarIcon()

    private var remembered: [CGDirectDisplayID: NSRect] = [:]
    private weak var menuWindow: NSWindow?
    /// The top left corner the menu window was given for this opening, kept through its own resizes.
    private var heldTopLeft: NSPoint?
    private var adjusting = false
    /// A place worked out from the pointer, kept only if the menu then really opens: the hidden window also moves when
    /// its content changes size, with the pointer anywhere.
    private var unconfirmed: (display: CGDirectDisplayID, frame: NSRect, at: Date)?
    private var started = false
    private var lastLogged = ""

    func start() {
        guard !started else { return }
        started = true
        // Selector observers run inside the move itself, on the main thread, before the window is shown.
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(windowChanged(_:)), name: NSWindow.didMoveNotification, object: nil)
        center.addObserver(self, selector: #selector(windowChanged(_:)), name: NSWindow.didResizeNotification, object: nil)
        center.addObserver(self, selector: #selector(windowBecameKey(_:)), name: NSWindow.didBecomeKeyNotification, object: nil)
        center.addObserver(self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        noteReportedFrames()
    }

    @objc private func windowChanged(_ note: Notification) {
        guard let window = note.object as? NSWindow else { return }
        changed(window)
    }

    @objc private func windowBecameKey(_ note: Notification) {
        guard let window = note.object as? NSWindow else { return }
        becameKey(window)
    }

    /// Frames are in global coordinates, which a new arrangement shifts.
    @objc private func screensChanged() {
        remembered.removeAll()
        unconfirmed = nil
    }

    /// The icon's frame on `screen` for the brightness popup, or `nil` when it is not known or the icon is hidden.
    func frame(on screen: NSScreen) -> NSRect? {
        noteReportedFrames()
        let screens = NSScreen.screens
        guard let index = screens.firstIndex(of: screen) else { return nil }
        return MenuBarIconPlace.forPopup(on: index, reported: reportedFrames, remembered: rememberedByIndex(screens),
                                         screens: screens.map(\.menuBarPlace))
    }

    /// One line for the diagnostics: what AppKit reports and what is remembered.
    var summary: String {
        let screens = NSScreen.screens.map(\.menuBarPlace)
        let reported = reportedFrames.map { frame in
            Self.text(frame) + (MenuBarIconPlace.believableScreen(for: frame, among: screens) == nil ? " (not believable)" : "")
        }
        let kept = remembered.map { "display \($0.key) \(Self.text($0.value))" }.sorted()
        return "menu bar icon: AppKit reports \(reported.isEmpty ? "nothing on screen" : reported.joined(separator: ", "))"
            + "; remembered \(kept.isEmpty ? "nothing" : kept.joined(separator: ", "))"
    }

    /// Called by the menu's content once it is in its window: from then on the window is placed before it shows. The
    /// first opening is already on screen by now, so it is put right at once.
    func adopt(_ window: NSWindow) {
        guard menuWindow !== window else { return }
        menuWindow = window
        DiagnosticsLog.shared.add("menu: window \(window.className), \(window.isVisible ? "already showing" : "hidden") when its content arrived")
        place(window)
        if window.isVisible { becameKey(window) }
    }

    // MARK: - Tracking

    private var statusWindows: [NSWindow] {
        NSApp.windows.filter { $0.className.contains("NSStatusBarWindow") }
    }

    /// Frames of the icon's windows that are on a screen at all. AppKit keeps spare ones parked off screen.
    private var reportedFrames: [NSRect] {
        let screens = NSScreen.screens
        return statusWindows.map(\.frame).filter { frame in
            frame.width > 0 && frame.height > 0 && screens.contains { $0.frame.intersects(frame) }
        }
    }

    private func rememberedByIndex(_ screens: [NSScreen]) -> [Int: NSRect] {
        var result: [Int: NSRect] = [:]
        for (index, screen) in screens.enumerated() {
            if let id = screen.displayID, let frame = remembered[id] { result[index] = frame }
        }
        return result
    }

    private func noteReportedFrames() {
        let screens = NSScreen.screens
        let places = screens.map(\.menuBarPlace)
        for frame in reportedFrames {
            guard let index = MenuBarIconPlace.believableScreen(for: frame, among: places), let id = screens[index].displayID else { continue }
            remembered[id] = frame
        }
    }

    private func changed(_ window: NSWindow) {
        if window.className.contains("NSStatusBarWindow") {
            noteReportedFrames()
        } else if window === menuWindow, !adjusting {
            if window.isVisible { hold(window) } else { place(window) }
        }
    }

    private func becameKey(_ window: NSWindow) {
        guard window === menuWindow, let found = unconfirmed else { return }
        unconfirmed = nil
        if Date().timeIntervalSince(found.at) < 1 { remembered[found.display] = found.frame }
    }

    // MARK: - The menu window

    /// Decides where the opening menu belongs and moves it there if the system put it somewhere else.
    private func place(_ window: NSWindow) {
        noteReportedFrames()
        heldTopLeft = nil
        let screens = NSScreen.screens
        let places = screens.map(\.menuBarPlace)
        let pointer = NSEvent.mouseLocation
        let active = NSScreen.main.flatMap { screens.firstIndex(of: $0) }
        guard let answer = MenuBarIconPlace.forMenu(reported: reportedFrames, remembered: rememberedByIndex(screens), pointer: pointer,
                                                    activeScreen: active, screens: places) else {
            log("menu: icon's place unknown, window left at \(Self.text(window.frame))")
            return
        }
        let screen = screens[answer.screen]
        // The system hangs the window from the icon's left edge, two points under the menu bar (macOS 27.3).
        let origin = MenuBarIconPlace.windowOrigin(size: window.frame.size, under: answer.frame, on: screen.frame)
        let topLeft = NSPoint(x: origin.x, y: origin.y + window.frame.height)
        let offBy = max(abs(window.frame.minX - topLeft.x), abs(window.frame.maxY - topLeft.y))
        if answer.source == .pointer, let id = screen.displayID {
            unconfirmed = (id, answer.frame, Date())
        }
        guard offBy > 1 else { return }
        if answer.source == .reported, offBy < 40 {
            // The system hung it from this same frame, by a rule a little different from the one assumed here: its call.
            log("menu: the system's place \(Self.text(window.frame)) is \(Int(offBy)) pt from the expected one under \(Self.text(answer.frame))")
            return
        }
        let from = window.frame
        move(window, topLeft: topLeft)
        heldTopLeft = topLeft
        log("menu: moved from \(Self.text(from)) to \(Self.text(window.frame)), icon at \(Self.text(answer.frame)) (\(answer.source.rawValue))")
    }

    /// While the menu is open the system may lay it out again from the same wrong frame; keep the corner it was given.
    private func hold(_ window: NSWindow) {
        guard let heldTopLeft else { return }
        guard abs(window.frame.minX - heldTopLeft.x) > 1 || abs(window.frame.maxY - heldTopLeft.y) > 1 else { return }
        move(window, topLeft: heldTopLeft)
    }

    private func move(_ window: NSWindow, topLeft: NSPoint) {
        adjusting = true
        window.setFrameTopLeftPoint(topLeft)
        adjusting = false
    }

    private func log(_ message: String) {
        guard message != lastLogged else { return }
        lastLogged = message
        DiagnosticsLog.shared.add(message)
    }

    private static func text(_ rect: NSRect) -> String {
        "(\(Int(rect.minX)),\(Int(rect.minY)) \(Int(rect.width))x\(Int(rect.height)))"
    }
}

private extension NSScreen {
    var menuBarPlace: MenuBarIconPlace.Screen {
        MenuBarIconPlace.Screen(frame: frame, barHeight: frame.maxY - visibleFrame.maxY)
    }
}

/// Sits behind the menu's content and hands its window to `MenuBarIcon`.
struct MenuWindowAdopter: NSViewRepresentable {
    final class Marker: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            MenuBarIcon.shared.adopt(window)
        }
    }

    func makeNSView(context: Context) -> Marker { Marker() }
    func updateNSView(_ nsView: Marker, context: Context) {}
}
