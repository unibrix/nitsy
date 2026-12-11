// Draws the DMG window background: a gradient, a glow behind each icon spot, an arrow from the app to Applications
// and an optional hint line. Run it through make-background.sh, which passes dmg.conf in DMG_* variables.
//
//   swift background.swift OUT_DIR
//
// Writes OUT_DIR/background.png (window size, 72 dpi) and OUT_DIR/background@2x.png (twice the pixels, 144 dpi).
// With DMG_PREVIEW=1 it also writes OUT_DIR/preview.png: the window with both icons and their names, the way Finder
// draws them in Light and Dark mode. It prints how readable the icon names are over the background.

import AppKit
import UniformTypeIdentifiers

setvbuf(stdout, nil, _IOLBF, 0)  // keep printed lines in order with the warnings on stderr
let env = ProcessInfo.processInfo.environment

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("error: \(message)\n".utf8))
    exit(1)
}

func number(_ key: String, _ fallback: CGFloat) -> CGFloat {
    guard let text = env[key], !text.isEmpty else { return fallback }
    guard let value = Double(text) else { fail("\(key)=\(text) is not a number") }
    return CGFloat(value)
}

func color(_ key: String, _ fallback: String) -> NSColor? {
    let text = (env[key] ?? fallback).trimmingCharacters(in: .whitespaces)
    if text.isEmpty { return nil }
    let hex = text.hasPrefix("#") ? String(text.dropFirst()) : text
    guard hex.count == 6 || hex.count == 8, let value = UInt32(hex, radix: 16) else {
        fail("\(key)=\(text) is not #RRGGBB or #RRGGBBAA")
    }
    let rgba = hex.count == 6 ? value << 8 | 0xFF : value
    func channel(_ shift: UInt32) -> CGFloat { CGFloat((rgba >> shift) & 0xFF) / 255 }
    return NSColor(srgbRed: channel(24), green: channel(16), blue: channel(8), alpha: channel(0))
}

guard CommandLine.arguments.count == 2 else { fail("usage: swift background.swift OUT_DIR") }
let outDir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)

let size = CGSize(width: number("DMG_WINDOW_WIDTH", 600), height: number("DMG_WINDOW_HEIGHT", 400))
let iconSize = number("DMG_ICON_SIZE", 128)
let textSize = number("DMG_TEXT_SIZE", 13)
let appSpot = CGPoint(x: number("DMG_APP_X", 160), y: number("DMG_APP_Y", 180))
let applicationsSpot = CGPoint(x: number("DMG_APPLICATIONS_X", 440), y: number("DMG_APPLICATIONS_Y", 180))
guard let top = color("DMG_BG_TOP", "#6F7C93") else { fail("BG_TOP needs a colour") }
let bottom = color("DMG_BG_BOTTOM", "#5D697F") ?? top
let spot = color("DMG_SPOT_COLOR", "")
let arrowStyle = env["DMG_ARROW_STYLE"] ?? "arrow"
let arrowColor = color("DMG_ARROW_COLOR", "#FFFFFFE6") ?? .white
let arrowWidth = number("DMG_ARROW_WIDTH", 5)
let arrowBend = number("DMG_ARROW_BEND", 0.16)
let arrowGap = number("DMG_ARROW_GAP", 20)
let hint = env["DMG_HINT_TEXT"] ?? ""
let hintColor = color("DMG_HINT_COLOR", "#FFFFFFD9") ?? .white
let hintSize = number("DMG_HINT_SIZE", 13)
let hintBottom = number("DMG_HINT_BOTTOM", 46)
let appName = env["DMG_APP_NAME"] ?? "MyApp"
let appPath = env["DMG_APP_PATH"] ?? ""

guard ["arrow", "chevron", "none"].contains(arrowStyle) else { fail("DMG_ARROW_STYLE must be arrow, chevron or none") }

// MARK: - Geometry (points, origin at the window's top-left corner, y going down, like Finder's icon positions)

extension CGPoint {
    static func + (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x + b.x, y: a.y + b.y) }
    static func - (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x - b.x, y: a.y - b.y) }
    static func * (a: CGPoint, k: CGFloat) -> CGPoint { CGPoint(x: a.x * k, y: a.y * k) }
    var length: CGFloat { hypot(x, y) }
    var unit: CGPoint { length == 0 ? CGPoint(x: 1, y: 0) : self * (1 / length) }
    func rotated(by degrees: CGFloat) -> CGPoint {
        let r = degrees * .pi / 180
        return CGPoint(x: x * cos(r) - y * sin(r), y: x * sin(r) + y * cos(r))
    }
}

/// Where Finder puts an icon's name: just under the icon, centred on it.
func labelRect(under center: CGPoint) -> CGRect {
    let width = max(iconSize * 1.4, 110)
    return CGRect(x: center.x - width / 2, y: center.y + iconSize / 2 + 4, width: width, height: ceil(textSize * 1.3))
}

func strokeOpen(_ points: [CGPoint]) {
    let path = NSBezierPath()
    path.move(to: points[0])
    for point in points.dropFirst() { path.line(to: point) }
    path.lineWidth = arrowWidth
    path.lineCapStyle = .round
    path.lineJoinStyle = .round
    path.stroke()
}

func drawArrow() {
    let direction = (applicationsSpot - appSpot).unit
    let start = appSpot + direction * (iconSize / 2 + arrowGap)
    let end = applicationsSpot - direction * (iconSize / 2 + arrowGap)
    let length = (end - start).length
    guard length > arrowWidth * 4 else { return }
    arrowColor.setStroke()

    switch arrowStyle {
    case "arrow":
        // A quadratic curve that bows away from the window's bottom edge (to the left of the direction of travel).
        let normal = CGPoint(x: direction.y, y: -direction.x)
        let control = (start + end) * 0.5 + normal * (arrowBend * length)
        let shaft = NSBezierPath()
        shaft.move(to: start)
        shaft.curve(to: end, controlPoint1: start + (control - start) * (2.0 / 3.0),
                    controlPoint2: end + (control - end) * (2.0 / 3.0))
        shaft.lineWidth = arrowWidth
        shaft.lineCapStyle = .round
        shaft.stroke()
        let back = (control - end).unit * (arrowWidth * 3.4)
        strokeOpen([end + back.rotated(by: 38), end, end + back.rotated(by: -38)])
    case "chevron":
        let arm = min(iconSize * 0.3, length * 0.45)
        let tip = (start + end) * 0.5 + direction * (arm * 0.4)
        let back = direction * -arm
        strokeOpen([tip + back.rotated(by: 42), tip, tip + back.rotated(by: -42)])
    default:
        break
    }
}

func drawBackground() {
    let gradient = NSGradient(colors: [top, bottom], atLocations: [0, 1], colorSpace: .sRGB)!
    gradient.draw(from: .zero, to: CGPoint(x: 0, y: size.height),
                  options: NSGradient.DrawingOptions([.drawsBeforeStartingLocation, .drawsAfterEndingLocation]))

    if let spot {
        let glow = NSGradient(colors: [spot, spot.withAlphaComponent(0)], atLocations: [0, 1], colorSpace: .sRGB)!
        for center in [appSpot, applicationsSpot] {
            glow.draw(fromCenter: center, radius: 0, toCenter: center, radius: iconSize * 0.85, options: [])
        }
    }

    drawArrow()

    if !hint.isEmpty {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: hintSize, weight: .medium),
            .foregroundColor: hintColor,
            .paragraphStyle: paragraph,
        ]
        let text = NSAttributedString(string: hint, attributes: attributes)
        let height = ceil(text.size().height)
        text.draw(in: CGRect(x: 20, y: size.height - hintBottom - height, width: size.width - 40, height: height))
    }
}

// MARK: - Rendering

/// Draws into an sRGB bitmap of exactly size × scale pixels. NSImage + lockFocus would draw at the screen's backing
/// scale, so on a Retina Mac the 1x file would come out twice as big and Finder would show it doubled. A deviceRGB
/// bitmap would shift the colours away from the ones in dmg.conf.
func render(_ canvas: CGSize, scale: CGFloat, _ draw: () -> Void) -> NSBitmapImageRep {
    let width = Int((canvas.width * scale).rounded())
    let height = Int((canvas.height * scale).rounded())
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let cg = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { fail("could not create a bitmap") }

    cg.translateBy(x: 0, y: CGFloat(height))
    cg.scaleBy(x: scale, y: -scale)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
    draw()
    NSGraphicsContext.restoreGraphicsState()

    guard let image = cg.makeImage() else { fail("could not create a bitmap") }
    let rep = NSBitmapImageRep(cgImage: image)
    rep.size = canvas  // points, so the PNG says 72 dpi at 1x and 144 dpi at 2x
    return rep
}

func write(_ rep: NSBitmapImageRep, _ name: String) {
    guard let png = rep.representation(using: .png, properties: [:]) else { fail("could not encode \(name)") }
    do {
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
        try png.write(to: outDir.appendingPathComponent(name))
    } catch { fail("could not write \(name): \(error.localizedDescription)") }
    print("Wrote \(outDir.appendingPathComponent(name).path) (\(rep.pixelsWide)×\(rep.pixelsHigh))")
}

let oneX = render(size, scale: 1, drawBackground)
write(oneX, "background.png")
write(render(size, scale: 2, drawBackground), "background@2x.png")

// MARK: - Readability of the icon names

func linear(_ byte: Int) -> CGFloat {
    let c = CGFloat(byte) / 255
    return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
}

/// Mean relative luminance (WCAG) of the background under a rectangle, from the raw sRGB bytes of the 1x bitmap
/// (pixel rows run top-down). colorAt(x:y:) is not used: its colour space conversion shifts the values.
func luminance(in rect: CGRect) -> CGFloat {
    var total: CGFloat = 0
    var count: CGFloat = 0
    var pixel = [Int](repeating: 0, count: 4)
    let xs = max(0, Int(rect.minX))..<min(oneX.pixelsWide, Int(rect.maxX))
    let ys = max(0, Int(rect.minY))..<min(oneX.pixelsHigh, Int(rect.maxY))
    for y in ys {
        for x in xs {
            oneX.getPixel(&pixel, atX: x, y: y)
            total += 0.2126 * linear(pixel[0]) + 0.7152 * linear(pixel[1]) + 0.0722 * linear(pixel[2])
            count += 1
        }
    }
    return count == 0 ? 0 : total / count
}

let underNames = [appSpot, applicationsSpot].map { luminance(in: labelRect(under: $0)) }
let lightMode = (underNames.min()! + 0.05) / 0.05  // dark names over the darker of the two spots
let darkMode = 1.05 / (underNames.max()! + 0.05)  // light names over the lighter one
print(String(format: "Icon names: %.1f:1 contrast in Light mode, %.1f:1 in Dark mode (3:1 or more reads fine).",
             lightMode, darkMode))
if min(lightMode, darkMode) < 3 {
    let mode = lightMode < darkMode ? "Light" : "Dark"
    FileHandle.standardError.write(Data(("warning: the icon names will be hard to read in \(mode) mode; "
        + "a mid-tone under the names keeps both modes readable.\n").utf8))
}

// MARK: - Preview

guard env["DMG_PREVIEW"] == "1" else { exit(0) }

let appIcon = !appPath.isEmpty && FileManager.default.fileExists(atPath: appPath)
    ? NSWorkspace.shared.icon(forFile: appPath)
    : NSWorkspace.shared.icon(for: .applicationBundle)
let folderIcon = NSWorkspace.shared.icon(forFile: "/Applications")
let gap: CGFloat = 24
let caption: CGFloat = 30
let canvas = CGSize(width: size.width * 2 + gap * 3, height: size.height + caption + gap)

let preview = render(canvas, scale: 2) {
    NSColor(srgbRed: 0.93, green: 0.93, blue: 0.94, alpha: 1).setFill()
    CGRect(origin: .zero, size: canvas).fill()
    for (index, (mode, label)) in [("Light mode", NSColor(white: 0, alpha: 0.85)),
                                   ("Dark mode", NSColor(white: 1, alpha: 0.9))].enumerated() {
        let origin = CGPoint(x: gap + CGFloat(index) * (size.width + gap), y: caption)
        NSAttributedString(string: mode, attributes: [
            .font: NSFont.systemFont(ofSize: 12, weight: .semibold),
            .foregroundColor: NSColor(white: 0.35, alpha: 1),
        ]).draw(at: CGPoint(x: origin.x, y: 9))

        NSGraphicsContext.saveGraphicsState()
        let shift = NSAffineTransform()
        shift.translateX(by: origin.x, yBy: origin.y)
        shift.concat()
        CGRect(origin: .zero, size: size).clip()
        drawBackground()
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byTruncatingMiddle
        for (center, icon, name) in [(appSpot, appIcon, appName), (applicationsSpot, folderIcon, "Applications")] {
            icon.draw(in: CGRect(x: center.x - iconSize / 2, y: center.y - iconSize / 2, width: iconSize, height: iconSize),
                      from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            NSAttributedString(string: name, attributes: [
                .font: NSFont.systemFont(ofSize: textSize), .foregroundColor: label, .paragraphStyle: paragraph,
            ]).draw(in: labelRect(under: center))
        }
        NSGraphicsContext.restoreGraphicsState()
    }
}
write(preview, "preview.png")
