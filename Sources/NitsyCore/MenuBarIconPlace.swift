import CoreGraphics

/// Works out where the menu bar icon is when AppKit's answer cannot be relied on.
///
/// On macOS 27 the system places the icon's window and tells the app where it is. With two displays that each have a
/// menu bar, the reported frame goes wrong as soon as the other display becomes the active one, and stays wrong after
/// coming back: it is pushed against a screen's right edge, or lies across two screens, while the icon is still drawn
/// in its real place (seen on 27.3). A window hung from that frame opens at the top right of the screen.
///
/// So a reported frame is checked before it is used, the last frame that passed is kept for each screen, and a click
/// gives the place away through the pointer. Coordinates are AppKit's: global, y up.
public enum MenuBarIconPlace {
    /// A screen and the height of its menu bar.
    public struct Screen: Equatable, Sendable {
        public var frame: CGRect
        public var barHeight: CGFloat

        public init(frame: CGRect, barHeight: CGFloat) {
            self.frame = frame
            self.barHeight = barHeight
        }

        /// The strip along the top where menu bar icons can be. Taller than the bar itself by a few points, so a frame
        /// that sits a point or two off still counts.
        var band: CGRect {
            let height = max(barHeight, 24) + 8
            return CGRect(x: frame.minX, y: frame.maxY - height, width: frame.width, height: height + 2)
        }
    }

    public enum Source: String, Sendable {
        /// AppKit's own frame, which passed the checks.
        case reported
        /// The last frame that passed them on this screen.
        case remembered
        /// An icon-sized rectangle around the pointer.
        case pointer
    }

    public struct Answer: Equatable, Sendable {
        public var frame: CGRect
        public var source: Source
        /// Index into the screens that were passed in.
        public var screen: Int
    }

    /// The screen whose menu bar `frame` can really be in: wholly inside that screen's top strip, and away from both
    /// its side edges, where the Apple menu and the clock are. The wrong frames seen so far all fail this.
    public static func believableScreen(for frame: CGRect, among screens: [Screen]) -> Int? {
        guard frame.width > 0, frame.height > 0 else { return nil }
        return screens.firstIndex { screen in
            let band = screen.band
            return frame.minX > band.minX + 1 && frame.maxX < band.maxX - 1 && frame.minY >= band.minY && frame.maxY <= band.maxY
        }
    }

    /// The icon's frame for a menu that is opening.
    ///
    /// A click leaves the pointer on the icon, so with the pointer in a menu bar the answer has to hold the pointer:
    /// AppKit's frame if it does, else the remembered one if it does, else a rectangle around the pointer. With the
    /// pointer elsewhere the menu was opened from the keyboard: AppKit's frame if believable, else the remembered one
    /// on the active screen. `nil` means nothing better is known than where the system put the window.
    ///
    /// - Parameters:
    ///   - reported: every frame AppKit has for the icon's windows; spare ones are parked off screen and fall out.
    ///   - remembered: the last believable frame by screen index.
    ///   - activeScreen: the screen with the active menu bar.
    public static func forMenu(reported: [CGRect], remembered: [Int: CGRect], pointer: CGPoint, activeScreen: Int?,
                               screens: [Screen]) -> Answer? {
        let believable = reported.compactMap { frame in believableScreen(for: frame, among: screens).map { (frame, $0) } }
        guard let under = screens.firstIndex(where: { $0.band.contains(pointer) }) else {
            if let (frame, screen) = believable.first { return Answer(frame: frame, source: .reported, screen: screen) }
            if let activeScreen, let frame = remembered[activeScreen] {
                return Answer(frame: frame, source: .remembered, screen: activeScreen)
            }
            return nil
        }
        func holdsPointer(_ frame: CGRect) -> Bool { frame.minX - 3 <= pointer.x && pointer.x <= frame.maxX + 3 }
        let here = believable.filter { $0.1 == under }.map(\.0)
        if let frame = here.first(where: holdsPointer) { return Answer(frame: frame, source: .reported, screen: under) }
        if let frame = remembered[under], holdsPointer(frame) { return Answer(frame: frame, source: .remembered, screen: under) }
        // Believable, on this screen, but not under the pointer: opened from the keyboard with the pointer resting in
        // the menu bar. No wrong frame has been seen that looks this right.
        if let frame = here.first { return Answer(frame: frame, source: .reported, screen: under) }
        let width = reported.first { $0.width > 0 }?.width ?? 28
        let band = screens[under].band
        let height = max(screens[under].barHeight, 24)
        let x = min(max(pointer.x - width / 2, band.minX), band.maxX - width)
        let frame = CGRect(x: x, y: screens[under].frame.maxY - height, width: width, height: height)
        return Answer(frame: frame, source: .pointer, screen: under)
    }

    /// The icon's frame on one screen with no pointer to go by, for the brightness popup: AppKit's frame when it is
    /// believable and on that screen, else the remembered one. `nil` when the icon is not on any screen at all, which is
    /// how a menu bar manager hides it: then nothing is remembered either.
    public static func forPopup(on screen: Int, reported: [CGRect], remembered: [Int: CGRect], screens: [Screen]) -> CGRect? {
        if let frame = reported.first(where: { believableScreen(for: $0, among: screens) == screen }) { return frame }
        let somewhereOnScreen = reported.contains { frame in
            frame.width > 0 && frame.height > 0 && screens.contains { $0.frame.intersects(frame) }
        }
        return somewhereOnScreen ? remembered[screen] : nil
    }

    /// Where a window of `size` goes to hang from `icon` the way the system hangs it: `lead` points right of the icon's
    /// left edge, `gap` points below it, and kept on the screen.
    public static func windowOrigin(size: CGSize, under icon: CGRect, on screen: CGRect, lead: CGFloat = 0, gap: CGFloat = 2) -> CGPoint {
        let x = min(max(icon.minX + lead, screen.minX), screen.maxX - size.width)
        return CGPoint(x: x, y: icon.minY - gap - size.height)
    }
}
