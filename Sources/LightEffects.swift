import Foundation

/// Brightness curves sampled on the Mac. The fixture stays in its current color mode.
enum LightEffect: String, CaseIterable, Identifiable {
    case breathe = "Breathe"
    case candlelight = "Candlelight"
    case slowFade = "Slow fade"

    var id: Self { self }
    static var defaultEffect: Self { .breathe }

    func brightness(at elapsed: TimeInterval, ceiling: Int) -> Int {
        let maximum = min(100, max(0, ceiling))
        guard maximum > 0, elapsed.isFinite, elapsed > 0 else { return maximum }

        // At time zero each wave starts at the captured brightness.
        func wave(period: TimeInterval) -> Double {
            let phase = elapsed.truncatingRemainder(dividingBy: period) / period
            return (1 + cos(phase * 2 * .pi)) / 2
        }

        let proportion: Double
        switch self {
        case .breathe:
            proportion = 0.45 + 0.55 * wave(period: 8)
        case .candlelight:
            proportion = 0.65 + 0.19 * wave(period: 3.1)
                + 0.11 * wave(period: 5.7) + 0.05 * wave(period: 2.3)
        case .slowFade:
            proportion = 0.15 + 0.85 * wave(period: 30)
        }
        return min(maximum, max(0, Int((Double(maximum) * proportion).rounded())))
    }
}
