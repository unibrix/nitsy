import NitsyCore
import SwiftUI

/// A brightness slider drawn like the system's brightness banner on macOS 27: the sun, then a thin bar cut into the
/// same sixteen segments as the popup, lit up to the value. The measures are the banner's own (macOS 27.2). The value
/// runs along the bar, so a press on the sun gives 0 and the far end 100%. Click or drag anywhere on the row.
/// VoiceOver and keyboard users get a standard slider in its place.
struct BrightnessSlider: View {
    let value: Double?
    let onChange: @MainActor (Double) -> Void

    private static let height: CGFloat = 28
    private static let sunSize: CGFloat = 27
    private static let sunToBar: CGFloat = 13
    private static let barHeight: CGFloat = 4
    private static let unlit = 0.2

    @State private var dragValue: Double?

    var body: some View {
        GeometryReader { geometry in
            let barStart = Self.sunSize + Self.sunToBar
            let barWidth = max(geometry.size.width - barStart, 1)
            let shown = dragValue ?? value ?? 0
            HStack(spacing: Self.sunToBar) {
                Image(systemName: "sun.max.fill")
                    .font(.system(size: 24, weight: .medium))
                    .frame(width: Self.sunSize, height: Self.sunSize)
                ZStack(alignment: .leading) {
                    Rectangle().fill(Color.primary.opacity(Self.unlit))
                    Rectangle().fill(Color.primary).frame(width: barWidth * shown)
                }
                .frame(width: barWidth, height: Self.barHeight)
                .mask(BrightnessBarSegments())
            }
            .frame(height: Self.height)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { drag in
                        let newValue = Brightness.clamp((drag.location.x - barStart) / barWidth)
                        dragValue = newValue
                        onChange(newValue)
                    }
                    .onEnded { _ in dragValue = nil }
            )
        }
        .frame(height: Self.height)
        .opacity(value == nil ? 0.45 : 1)
        .allowsHitTesting(value != nil)
        .accessibilityRepresentation {
            // Binding's setter is @Sendable; like everything else here it runs on the main thread.
            Slider(value: Binding(get: { value ?? 0 }, set: { level in MainActor.assumeIsolated { onChange(level) } }),
                   in: 0 ... 1) { Text("Brightness") }
                .disabled(value == nil)
        }
    }
}

/// The banner's bar: `Brightness.barCount` segments with a hairline between them, square where they meet and round at
/// the bar's two ends.
struct BrightnessBarSegments: Shape {
    var gap: CGFloat = 1

    func path(in rect: CGRect) -> Path {
        let count = Brightness.barCount
        let width = (rect.width - gap * CGFloat(count - 1)) / CGFloat(count)
        let end = rect.height / 2
        var path = Path()
        for index in 0 ..< count {
            let segment = CGRect(x: rect.minX + CGFloat(index) * (width + gap), y: rect.minY, width: width, height: rect.height)
            path.addRoundedRect(in: segment, cornerRadii: RectangleCornerRadii(
                topLeading: index == 0 ? end : 0, bottomLeading: index == 0 ? end : 0,
                bottomTrailing: index == count - 1 ? end : 0, topTrailing: index == count - 1 ? end : 0))
        }
        return path
    }
}
