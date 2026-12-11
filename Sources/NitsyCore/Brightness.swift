import Foundation

/// Brightness as Nitsy handles it: a fraction 0…1 of the monitor's maximum, moved in steps like the Mac's own keys.
public enum Brightness {
    /// Bars in the popup, chiclets in the system bezel, and the default number of key steps across the range.
    public static let barCount = 16
    /// Option+Shift divides a step by this, as with the Mac's own brightness and volume keys.
    public static let fineStepDivisor = 4
    /// Automatic restores never go below this fraction unless the user sets another floor for the display.
    public static let defaultFloor = 0.10

    public static func clamp(_ fraction: Double) -> Double { min(max(fraction, 0), 1) }

    /// One key step from `current`: snaps to the step grid, then moves one step. A fine step is a quarter of a normal
    /// one; a normal step after fine ones snaps back onto the whole-step grid.
    public static func step(from current: Double, up: Bool, steps: Int, fine: Bool) -> Double {
        let delta = 1.0 / Double(max(steps, 1) * (fine ? fineStepDivisor : 1))
        return clamp((current / delta).rounded() * delta + (up ? delta : -delta))
    }

    /// The raw VCP value for a fraction of the monitor's maximum.
    public static func raw(_ fraction: Double, maximum: UInt16) -> UInt16 {
        UInt16((clamp(fraction) * Double(maximum)).rounded())
    }

    /// The fraction a raw VCP value stands for, or nil while the maximum is unknown.
    public static func fraction(_ raw: UInt16, maximum: UInt16) -> Double? {
        maximum > 0 ? clamp(Double(raw) / Double(maximum)) : nil
    }

    /// How much of bar `index` (0-based) is lit at `fraction`, in quarters of a bar: 0, 0.25, 0.5, 0.75 or 1.
    public static func barFill(_ fraction: Double, index: Int, bars: Int = barCount) -> Double {
        let quarters = Int((clamp(fraction) * Double(bars * fineStepDivisor)).rounded())
        let full = quarters / fineStepDivisor
        if index < full { return 1 }
        if index == full { return Double(quarters % fineStepDivisor) / Double(fineStepDivisor) }
        return 0
    }

    /// "25%", or "–" while unknown. Always written this way, for the diagnostics.
    public static func percentText(_ fraction: Double?) -> String {
        guard let fraction else { return "–" }
        return "\(Int((fraction * 100).rounded()))%"
    }

    /// A level as the user's region writes a percentage ("44%", "44 %"), or "–" while unknown. For the UI.
    public static func localizedPercent(_ fraction: Double?) -> String {
        guard let fraction else { return "–" }
        return clamp(fraction).formatted(.percent.precision(.fractionLength(0)))
    }
}
