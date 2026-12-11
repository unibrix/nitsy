import AppKit

/// The menu bar icon: an outline of the app icon, a display on its stand with the sun rising on its screen.
///
/// Drawn as a template image from a drawing handler, so it re-renders as vectors at any scale and takes the menu
/// bar's own colour in light and dark mode, like a system icon.
@MainActor
enum MenuBarGlyph {
    enum State: Hashable {
        /// Driving at least one display.
        case normal
        /// No DDC display found: the same glyph, dimmed, without the sun's rays.
        case off
        /// A display is not answering or reported an error: an exclamation mark on the screen.
        case troubled
    }

    private static var cache: [State: NSImage] = [:]

    static func image(for state: State) -> NSImage {
        if let cached = cache[state] { return cached }
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            draw(state)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = String(localized: "Nitsy brightness")
        cache[state] = image
        return image
    }

    private static func draw(_ state: State) {
        let ink = NSColor.black.withAlphaComponent(state == .off ? 0.45 : 1)
        ink.setStroke()
        ink.setFill()

        // Display: a rounded rectangle, its bottom edge the horizon the sun rises over.
        let screen = NSRect(x: 1.2, y: 2.2, width: 15.6, height: 10.3)
        let frame = NSBezierPath(roundedRect: screen, xRadius: 2.2, yRadius: 2.2)
        frame.lineWidth = 1.4
        frame.stroke()

        // Stand.
        let stand = NSBezierPath()
        stand.lineWidth = 1.4
        stand.lineCapStyle = .round
        stand.move(to: NSPoint(x: 9, y: 12.9)); stand.line(to: NSPoint(x: 9, y: 15.1))
        stand.move(to: NSPoint(x: 6.2, y: 15.9)); stand.line(to: NSPoint(x: 11.8, y: 15.9))
        stand.stroke()

        // What is on the screen stays inside it.
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: screen.insetBy(dx: 0.7, dy: 0.7)).addClip()
        switch state {
        case .troubled:
            let mark = NSBezierPath()
            mark.lineWidth = 1.6
            mark.lineCapStyle = .round
            mark.move(to: NSPoint(x: 9, y: 4.6)); mark.line(to: NSPoint(x: 9, y: 8.6))
            mark.stroke()
            NSBezierPath(ovalIn: NSRect(x: 8.05, y: 10.1, width: 1.9, height: 1.9)).fill()
        case .normal, .off:
            // Sun: a disc centred on the screen's bottom edge, so only its upper half shows.
            NSBezierPath(ovalIn: NSRect(x: 5.7, y: 9.2, width: 6.6, height: 6.6)).fill()
            if state == .normal {
                let rays = NSBezierPath()
                rays.lineWidth = 1.3
                rays.lineCapStyle = .round
                rays.move(to: NSPoint(x: 9, y: 7.6)); rays.line(to: NSPoint(x: 9, y: 5.4))
                rays.move(to: NSPoint(x: 6.1, y: 8.8)); rays.line(to: NSPoint(x: 4.6, y: 7.3))
                rays.move(to: NSPoint(x: 11.9, y: 8.8)); rays.line(to: NSPoint(x: 13.4, y: 7.3))
                rays.stroke()
            }
        }
        NSGraphicsContext.restoreGraphicsState()
    }
}
