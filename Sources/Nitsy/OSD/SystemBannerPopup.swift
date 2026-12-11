import AppKit
import NitsyCore
import SwiftUI
import SystemBannerUI

/// The brightness popup macOS itself shows on macOS 27: the system banner that drops from the menu bar. It is the same
/// window, view, glass, light and animation as the system's own volume and brightness banners, because it *is* the
/// system's code: the private SystemBannerUI framework, running in Nitsy's process.
///
/// How macOS shows these banners: MenuBarAgent hosts a `SystemBannerPresenter` (which holds the content and makes the
/// banner's SwiftUI view) in a `SystemBannerWindow`, under the menu bar item it belongs to. Other processes may only
/// ask MenuBarAgent for a banner with an Apple-private entitlement (`com.apple.private.menubar.system-banners`), so
/// Nitsy does MenuBarAgent's part itself: it hosts the presenter's view in the system's banner window under Nitsy's
/// menu bar icon, presents the brightness content, and dismisses it a moment after the last change.
///
/// All of this is private API, so `make()` checks it first: the framework's symbols, the window class, and the exact
/// shape of the brightness content (Nitsy builds that value itself, field by field). On any mismatch it returns nil and
/// Nitsy shows the Classic popup instead. Written against macOS 27.2.
@MainActor
final class SystemBannerPopup: BrightnessPopup, SystemBannerPresentationHost {
    /// MenuBarAgent's banner window, measured on macOS 27.2: the pill plus room for its shadow and the drop animation.
    static let windowSize = NSSize(width: 367, height: 151)
    /// The pill inside that window, from the window's top left, measured on macOS 27.2. Its bar lies on the pill's
    /// centre line and ends 31 pt before the pill's right edge.
    static let pillFrame = CGRect(x: 29.75, y: 10.5, width: 307.5, height: 65)
    /// How long the banner stays after the last change.
    private static let visibleFor: TimeInterval = 1.5
    /// The exit animation takes about half a second; the window comes down after this even if its end is never reported.
    private static let exitLimit: TimeInterval = 1.0

    private let presenter: SystemBannerPresenter
    /// Called when the banner's own slider is dragged: the display and the new level, 0…1.
    private let onSlide: (CGDirectDisplayID, Double) -> Void
    private var window: NSWindow?
    var menuLevelWindow: NSWindow? { window }
    private var displayID: CGDirectDisplayID = 0
    /// Bumped on every show; a pending dismiss only runs if nothing has shown the banner since it was scheduled.
    private var generation = 0
    /// The presenter asked to stay up (the pointer is over the banner, or its slider is being dragged).
    private var keptAlive = false
    /// A banner is up and not yet dismissed: a show updates it instead of starting a new one.
    private var presenting = false
    /// The level as a number, when it is wanted. The banner's content has no place for one, so Nitsy draws it over
    /// the pill, in the same window.
    private let percent: BannerPercentModel?

    private init(showsPercent: Bool, onSlide: @escaping (CGDirectDisplayID, Double) -> Void) {
        presenter = SystemBannerPresenter()
        self.onSlide = onSlide
        percent = showsPercent ? BannerPercentModel() : nil
        presenter.presentationHost = self
    }

    /// The system banner, or nil when this macOS does not have it in the shape Nitsy knows.
    static func make(showsPercent: Bool = false,
                     onSlide: @escaping (CGDirectDisplayID, Double) -> Void) -> SystemBannerPopup? {
        guard unavailableReason == nil else { return nil }
        return SystemBannerPopup(showsPercent: showsPercent, onSlide: onSlide)
    }

    /// Why the system banner cannot be used here, or nil when it can. Checked once.
    static let unavailableReason: String? = {
        // Weakly linked: on a macOS without the framework every symbol below is missing, and touching it would crash.
        let symbols = [
            "$s14SystemBannerUI0aB9PresenterCMa",                                  // SystemBannerPresenter metadata
            "$s14SystemBannerUI0aB9PresenterCACycfC",                              // SystemBannerPresenter.init()
            "$s14SystemBannerUI0aB9PresenterC7presentySbxAA0aB7ContentRzlFTj",     // present(_:)
            "$s14SystemBannerUI0aB9PresenterC7dismiss8animated10completionS2b_yyctFTj",
            "$s14SystemBannerUI0aB9PresenterC04makeB4View3forQrSi_tFTj",           // makeBannerView(for:)
            "$s14SystemBannerUI0aB9PresenterC04makeB4View3forQrSi_tFQOMQ",
            "$s14SystemBannerUI017DisplayBrightnessaB7ContentVMa",                 // the brightness content's metadata
        ]
        let defaultHandle = UnsafeMutableRawPointer(bitPattern: -2)  // RTLD_DEFAULT
        if let missing = symbols.first(where: { dlsym(defaultHandle, $0) == nil }) {
            return "SystemBannerUI symbol \(missing) not found"
        }
        guard let windowClass = NSClassFromString("SystemBannerUI.SystemBannerWindow"), windowClass is NSWindow.Type else {
            return "SystemBannerWindow not found"
        }
        return BrightnessBannerFields.mismatch
    }()

    // MARK: - BrightnessPopup

    func show(_ fraction: Double, on displayID: CGDirectDisplayID, fine: Bool) {
        guard let screen = NSScreen.screen(for: displayID), let content = BrightnessBannerFields.content(
            value: fraction, displayID: displayID, onValueChanged: { [weak self] _, new in
                DispatchQueue.main.async { self?.slid(to: new) }
            }) else {
            DiagnosticsLog.shared.add("popup: the system banner's brightness content could not be made")
            return
        }
        guard let window = window ?? makeWindow() else {
            DiagnosticsLog.shared.add("popup: the system banner window could not be made")
            return
        }
        self.window = window
        self.displayID = displayID
        generation += 1
        if !present(content) { DiagnosticsLog.shared.add("popup: the system banner refused the brightness content") }
        if !presenting {
            // The presenter makes the banner's view from what it is presenting, and none before anything is: so a new
            // banner gets a new view, made after present. Changes while it is up update that view in place.
            window.contentView = makeBannerView()
            presenting = true
        }
        percent?.fraction = fraction
        percent?.visible = true
        window.setFrame(Self.frame(on: screen), display: false)
        if !window.isVisible { window.orderFrontRegardless() }
        scheduleDismiss()
    }

    func dismiss() {
        generation += 1
        keptAlive = false
        presenting = false
        percent?.visible = false
        _ = presenter.dismiss(animated: false) {}
        window?.orderOut(nil)
    }

    // MARK: - SystemBannerPresentationHost

    nonisolated func presenter(_ presenter: SystemBannerPresenter, stayVisibleFor reasons: [SystemBannerKeepAliveReason]) {
        let keep = !reasons.isEmpty
        DispatchQueue.main.async { [weak self] in
            guard let self, self.keptAlive != keep else { return }
            self.keptAlive = keep
            if !keep { self.scheduleDismiss() }
        }
    }

    nonisolated func presenterDidDismissSystemBanner(_ presenter: SystemBannerPresenter, transitioning: Bool) {}

    // MARK: - Private

    /// Opens the existential, so the generic call gets the witness table the runtime instantiated for it.
    private func present<Content: SystemBannerContent>(_ content: Content) -> Bool {
        presenter.present(content)
    }

    private func makeWindow() -> NSWindow? {
        guard let windowClass = NSClassFromString("SystemBannerUI.SystemBannerWindow") as? NSObject.Type,
              let window = windowClass.init() as? NSWindow else { return nil }
        window.isReleasedWhenClosed = false
        return window
    }

    /// The banner's view, for what the presenter is presenting now.
    private func makeBannerView() -> NSView {
        let hosting = NSHostingView(rootView: presenter.makeBannerView(for: 0))
        // The window keeps MenuBarAgent's size; left to itself the hosting view would shrink it to the view's.
        hosting.sizingOptions = []
        hosting.frame = NSRect(origin: .zero, size: Self.windowSize)
        hosting.autoresizingMask = [.width, .height]
        guard let percent else { return hosting }
        let container = NSView(frame: hosting.frame)
        container.autoresizingMask = [.width, .height]
        container.addSubview(hosting)
        let label = PassthroughHostingView(rootView: BannerPercentLabel(model: percent))
        label.sizingOptions = []
        label.frame = container.bounds
        label.autoresizingMask = [.width, .height]
        container.addSubview(label)
        return container
    }

    private func scheduleDismiss() {
        let scheduled = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.visibleFor) { [weak self] in
            guard let self, self.generation == scheduled, !self.keptAlive else { return }
            self.presenting = false
            self.percent?.visible = false
            let animating = self.presenter.dismiss(animated: true) { [weak self] in
                DispatchQueue.main.async { self?.takeDown(ifStill: scheduled) }
            }
            // A refused dismiss means the banner is already gone, and its completion may never come: the window would
            // stay up, empty, over the menu bar. So it comes down now, or after the exit animation at the latest.
            if animating {
                DispatchQueue.main.asyncAfter(deadline: .now() + Self.exitLimit) { [weak self] in
                    self?.takeDown(ifStill: scheduled)
                }
            } else {
                self.takeDown(ifStill: scheduled)
            }
        }
    }

    /// Orders the window out, unless the banner has been shown again since the dismiss (a show during the exit
    /// animation keeps the window).
    private func takeDown(ifStill scheduled: Int) {
        guard generation == scheduled else { return }
        window?.orderOut(nil)
    }

    private func slid(to value: Double) {
        generation += 1
        percent?.fraction = min(max(value, 0), 1)
        onSlide(displayID, min(max(value, 0), 1))
        scheduleDismiss()
    }

    /// Hangs from the menu bar like the system's banners: the window's top at the menu bar's bottom edge, centered on
    /// Nitsy's menu bar icon, or at the top right when the icon is not on this screen.
    static func frame(on screen: NSScreen) -> NSRect {
        let size = windowSize
        let top = screen.visibleFrame.maxY
        var x = screen.frame.maxX - size.width
        if let icon = menuBarIconFrame(on: screen) {
            x = min(max(icon.midX - size.width / 2, screen.frame.minX), screen.frame.maxX - size.width)
        }
        return NSRect(x: x, y: top - size.height, width: size.width, height: size.height)
    }

    /// Where Nitsy's menu bar icon is on `screen`, if it is showing there. macOS 27 draws every menu bar icon into one
    /// Window Server strip, so the system window list has no window for it, but AppKit keeps the status item's own
    /// window in this process, with its real on-screen frame. A menu bar manager hides an item by pushing it off
    /// screen, which the containment check rejects.
    static func menuBarIconFrame(on screen: NSScreen) -> NSRect? {
        for window in NSApp.windows where window.className.contains("NSStatusBarWindow") {
            let frame = window.frame
            guard frame.width > 0, frame.height > 0, screen.frame.contains(NSPoint(x: frame.midX, y: frame.midY)) else {
                continue
            }
            return frame
        }
        return nil
    }

    /// Where the banner appears, for the diagnostics.
    static var anchorDescription: String {
        guard let screen = NSScreen.main, let icon = menuBarIconFrame(on: screen) else {
            return "menu bar icon not on the main screen; the banner falls back to the top right"
        }
        return "menu bar icon at x \(Int(icon.minX))–\(Int(icon.maxX)); the banner centers under it"
    }
}

/// The number over the banner: what it says, and whether the banner is up.
@MainActor
private final class BannerPercentModel: ObservableObject {
    @Published var fraction: Double = 0
    @Published var visible = false
}

/// The level under the end of the banner's bar, in the banner's white (its sun and bar stay white over a light
/// background too; seen in the dark appearance only). The pill drops in and lifts away inside the window; the number
/// fades in once it has landed and goes just before it leaves. Each new banner gets a new label, so the fade starts
/// from the label's own first appearance.
private struct BannerPercentLabel: View {
    @ObservedObject var model: BannerPercentModel
    @State private var landed = false

    var body: some View {
        let pill = SystemBannerPopup.pillFrame
        Text(Brightness.localizedPercent(model.fraction))
            .font(.system(size: 11, weight: .medium).monospacedDigit())
            .foregroundStyle(Color.white.opacity(0.9))
            .frame(width: 80, alignment: .trailing)
            .position(x: pill.maxX - 31 - 40, y: pill.midY + 14)
            .opacity(landed && model.visible ? 1 : 0)
            .animation(.easeIn(duration: 0.1), value: model.visible)
            .frame(width: SystemBannerPopup.windowSize.width, height: SystemBannerPopup.windowSize.height)
            .onAppear {
                withAnimation(.easeOut(duration: 0.2).delay(0.25)) { landed = true }
            }
    }
}

/// A hosting view the pointer passes through, so the banner under it keeps its hover and its slider.
private final class PassthroughHostingView<Content: View>: NSHostingView<Content> {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// The stored fields of SystemBannerUI's `DisplayBrightnessSystemBannerContent` on macOS 27.2, in order. The framework
/// has no public way to make that value, so Nitsy fills this struct and reinterprets it, after `mismatch` has confirmed
/// that the system type has exactly these fields: same names, same types, same order, same size.
private struct BrightnessBannerFields {
    var displayName: String?
    var value: Double
    var range: ClosedRange<Double>
    var isEnabled: Bool
    var duration: Double?
    var targetDisplayID: UInt32?
    var onValueChanged: ((Double, Double) -> Void)?

    /// The banner content for a level on a display, as the system's own protocol value.
    static func content(value: Double, displayID: CGDirectDisplayID,
                        onValueChanged: @escaping (Double, Double) -> Void) -> (any SystemBannerContent)? {
        // The banner draws nothing for a display name (tried on macOS 27.2), so it stays empty.
        let fields = BrightnessBannerFields(displayName: nil, value: min(max(value, 0), 1), range: 0 ... 1, isEnabled: true,
                                            duration: nil, targetDisplayID: displayID, onValueChanged: onValueChanged)
        // Cast at runtime, through Any: the runtime hands back a fully instantiated witness table. (The table the
        // linker sees has its inherited conformances filled in lazily; using it directly crashes in the framework.)
        return erase(unsafeBitCast(fields, to: DisplayBrightnessSystemBannerContent.self)) as? any SystemBannerContent
    }

    @inline(never) private static func erase(_ value: Any) -> Any { value }

    /// Why the system type does not match this struct, or nil when it does. Compares the fields Mirror reports for a
    /// zero-filled value of each (zero is a valid bit pattern for every field type here: nil, 0, false).
    static var mismatch: String? {
        let size = MemoryLayout<DisplayBrightnessSystemBannerContent>.size
        let alignment = MemoryLayout<DisplayBrightnessSystemBannerContent>.alignment
        guard size == MemoryLayout<Self>.size, alignment == MemoryLayout<Self>.alignment else {
            return "brightness content is \(size) bytes (align \(alignment)), expected \(MemoryLayout<Self>.size)"
        }
        func fields<T>(of _: T.Type) -> [String] {
            let raw = UnsafeMutableRawPointer.allocate(byteCount: MemoryLayout<T>.stride, alignment: MemoryLayout<T>.alignment)
            defer { raw.deallocate() }
            raw.initializeMemory(as: UInt8.self, repeating: 0, count: MemoryLayout<T>.stride)
            return Mirror(reflecting: raw.assumingMemoryBound(to: T.self).pointee).children
                .map { "\($0.label ?? "?"): \(type(of: $0.value))" }
        }
        let system = fields(of: DisplayBrightnessSystemBannerContent.self)
        let ours = fields(of: Self.self)
        return system == ours ? nil : "brightness content fields are \(system), expected \(ours)"
    }
}
