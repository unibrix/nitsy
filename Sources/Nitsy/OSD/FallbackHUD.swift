import AppKit
import NitsyCore
import SwiftUI

/// Nitsy's own square bezel, drawn to the measure of the system's Classic one (macOS 27.2). It stands in for the
/// Classic popup when this macOS does not provide the system one, and when the percentage is wanted: the system draws
/// its bezel in another process, with no place for a number.
@MainActor
final class FallbackHUD: BrightnessPopup {
    private static let size = NSSize(width: 200, height: 200)
    /// The system's Classic bezel sits this far above the bottom of the screen.
    private static let bottomMargin: CGFloat = 140
    private static let cornerRadius: CGFloat = 18
    /// The track's shade on the material, and the white of what is drawn on it. That white is added to the colour
    /// behind it (vibrancy), as the system's is; both measured against the system's bezel.
    private static let trackShade: CGFloat = 0.25
    fileprivate static let glyph = NSColor.white.withAlphaComponent(0.49)

    private let model: FallbackHUDModel
    private let presenter = PopupPresenter(visibleFor: 1.2)
    private var panel: NSPanel?
    #if DEBUG
    /// The bezel's window, for capturing it on screen.
    var debugWindow: NSWindow? { panel }
    #endif

    init(showsPercent: Bool = false) {
        model = FallbackHUDModel(showsPercent: showsPercent)
    }

    func show(_ fraction: Double, on displayID: CGDirectDisplayID, fine: Bool) {
        guard let screen = NSScreen.screen(for: displayID) else { return }
        let panel = self.panel ?? makePanel()
        self.panel = panel
        model.fraction = Brightness.clamp(fraction)
        let frame = screen.frame
        panel.setFrameOrigin(NSPoint(x: frame.midX - Self.size.width / 2, y: frame.minY + Self.bottomMargin))
        presenter.present(panel)
    }

    func dismiss() {
        if let panel { presenter.dismiss(panel) }
    }

    /// The dark material of the system's bezel (compared in the dark appearance only), the track as a plain shade on
    /// it, and the sun, chiclets and number above, drawn vibrant.
    private func makePanel() -> NSPanel {
        let panel = PopupPanel.make(size: Self.size)
        let bounds = NSRect(origin: .zero, size: Self.size)
        let effect = NSVisualEffectView(frame: bounds)
        effect.material = .hudWindow
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.appearance = NSAppearance(named: .vibrantDark)
        effect.maskImage = Self.mask

        let track = NSView(frame: NSRect(x: 20, y: Self.size.height - 180, width: 161, height: 8))
        track.wantsLayer = true
        track.layer?.backgroundColor = NSColor.black.withAlphaComponent(Self.trackShade).cgColor
        effect.addSubview(track)

        let content = VibrantHostingView(rootView: FallbackHUDView(model: model))
        content.frame = bounds
        effect.addSubview(content)
        panel.contentView = effect
        return panel
    }

    /// A rounded square that stretches from its middle, for the material's shape.
    private static let mask: NSImage = {
        let radius = cornerRadius
        let side = radius * 2 + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }()

    #if DEBUG
    /// The bezel's view at a level, on a flat dark square, for the offscreen previews: the layout only.
    static func previewView(fraction: Double, showsPercent: Bool) -> some View {
        let model = FallbackHUDModel(showsPercent: showsPercent)
        model.fraction = fraction
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: cornerRadius).fill(Color(white: 0.16))
            Rectangle().fill(Color.black.opacity(trackShade)).frame(width: 161, height: 8).offset(x: 20, y: 172)
            FallbackHUDView(model: model)
        }
        .frame(width: size.width, height: size.height)
        .environment(\.colorScheme, .dark)
    }
    #endif
}

@MainActor
private final class FallbackHUDModel: ObservableObject {
    @Published var fraction: Double = 0
    let showsPercent: Bool

    init(showsPercent: Bool) {
        self.showsPercent = showsPercent
    }
}

/// What the Classic bezel shows: the sun over a row of chiclets. The number, when wanted, sits between the two.
private struct FallbackHUDView: View {
    @ObservedObject var model: FallbackHUDModel

    var body: some View {
        ZStack {
            ClassicSun()
                .frame(width: 112, height: 112)
                .position(x: 100, y: 87)
            if model.showsPercent {
                Text(Brightness.localizedPercent(model.fraction))
                    .font(.system(size: 16, weight: .semibold).monospacedDigit())
                    .position(x: 100, y: 157.5)
            }
            ClassicChiclets(fraction: model.fraction)
                .position(x: 100.5, y: 176)
        }
        .foregroundStyle(Color(nsColor: FallbackHUD.glyph))
        .frame(width: 200, height: 200)
    }
}

/// A hosting view whose drawing takes up the colour of the material under it.
private final class VibrantHostingView<Content: View>: NSHostingView<Content> {
    override var allowsVibrancy: Bool { true }
}

/// The Classic bezel's sun: a ring and eight rays with round ends, in a 112 pt square.
private struct ClassicSun: Shape {
    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / 112
        let center = CGPoint(x: rect.midX, y: rect.midY)
        var lines = Path()
        lines.addEllipse(in: CGRect(x: center.x - 21 * scale, y: center.y - 21 * scale, width: 42 * scale, height: 42 * scale))
        for ray in 0 ..< 8 {
            let angle = Double(ray) * .pi / 4
            // The round ends add half the line's width to each: the rays reach from 32 to 56 pt from the centre.
            lines.move(to: CGPoint(x: center.x + 35 * scale * cos(angle), y: center.y + 35 * scale * sin(angle)))
            lines.addLine(to: CGPoint(x: center.x + 53 * scale * cos(angle), y: center.y + 53 * scale * sin(angle)))
        }
        return lines.strokedPath(StrokeStyle(lineWidth: 6 * scale, lineCap: .round))
    }
}

/// The lit part of the Classic bezel's level: sixteen chiclets over the track, each lit in quarters as after
/// Option+Shift steps. A quarter is a quarter of the chiclet's 10 pt pitch, as the system draws it.
private struct ClassicChiclets: View {
    let fraction: Double

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(0 ..< Brightness.barCount, id: \.self) { index in
                Rectangle()
                    .frame(width: min(10 * Brightness.barFill(fraction, index: index), 9), height: 6)
                    .offset(x: 1 + CGFloat(index) * 10, y: 1)
            }
        }
        .frame(width: 161, height: 8)
    }
}

/// The bezel's window: borderless, never takes focus or clicks, above normal windows, and on every Space, full-screen
/// ones included.
@MainActor
private enum PopupPanel {
    static func make(size: NSSize) -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        return panel
    }
}

/// Shows the bezel's panel, keeps it up while new changes keep arriving, then fades it out.
@MainActor
private final class PopupPresenter {
    private let visibleFor: TimeInterval
    /// Bumped on every show; a pending hide only runs if nothing has shown the panel since it was scheduled.
    private var generation = 0

    init(visibleFor: TimeInterval) {
        self.visibleFor = visibleFor
    }

    func present(_ panel: NSPanel) {
        generation += 1
        let shown = generation
        if !panel.isVisible { panel.alphaValue = 0 }
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.15
            panel.animator().alphaValue = 1
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + visibleFor) { [weak self, weak panel] in
            MainActor.assumeIsolated {
                guard let self, let panel, self.generation == shown else { return }
                NSAnimationContext.runAnimationGroup({ context in
                    context.duration = 0.3
                    panel.animator().alphaValue = 0
                }, completionHandler: { [weak self, weak panel] in
                    MainActor.assumeIsolated {
                        // A change during the fade brings the popup back; only hide it if nothing has shown it since.
                        guard let self, self.generation == shown else { return }
                        panel?.orderOut(nil)
                    }
                })
            }
        }
    }

    func dismiss(_ panel: NSPanel) {
        generation += 1
        panel.orderOut(nil)
    }
}
