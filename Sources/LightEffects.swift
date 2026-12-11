import Foundation
import SwiftUI

enum EffectCategory: String, CaseIterable, Identifiable {
    case ambient = "Ambient"
    case cinema = "Cinema"
    case color = "Color"
    case alert = "Sci-Fi & Alert"

    var id: Self { self }

    var systemImage: String {
        switch self {
        case .ambient: return "flame"
        case .cinema: return "film"
        case .color: return "paintpalette"
        case .alert: return "bolt.trianglebadge.exclamationmark"
        }
    }
}

enum EffectOutput: Equatable, Hashable {
    /// Modulates brightness only; preserves the fixture's current color/white mode.
    case brightnessOnly
    /// Modulates white color temperature (2500–10000 K in 100 K steps) and brightness.
    case cct(kelvin: Int)
    /// Modulates RGB channels (0–255) and brightness.
    case rgb(LightRGB)

    var requiredMode: LightMode? {
        switch self {
        case .brightnessOnly: return nil
        case .cct: return .cct
        case .rgb: return .rgb
        }
    }
}

struct EffectFrame: Equatable {
    let brightness: Int
    let output: EffectOutput
}

/// Procedural studio lighting effects sampled on the Mac.
enum LightEffect: String, CaseIterable, Identifiable {
    // Ambient & Organic (6)
    case breathe = "Breathe"
    case candlelight = "Candlelight"
    case slowFade = "Slow fade"
    case fireplace = "Fireplace"
    case campfire = "Campfire"
    case heartbeat = "Heartbeat"

    // Cinema & Practical (6)
    case lightning = "Lightning"
    case tvGlow = "TV Glow"
    case paparazzi = "Paparazzi"
    case badBulb = "Bad Bulb"
    case welding = "Welding Arc"
    case fireworks = "Fireworks"

    // Color & Mood (6)
    case aurora = "Aurora"
    case cyberpunk = "Cyberpunk"
    case lavaLamp = "Lava Lamp"
    case oceanSwell = "Ocean Swell"
    case sunsetDrift = "Sunset Drift"
    case spectrum = "Spectrum"

    // Sci-Fi & Alert (5)
    case police = "Police"
    case ambulance = "Ambulance"
    case redAlert = "Red Alert"
    case partyStrobe = "Party Strobe"
    case warpCore = "Warp Core"

    var id: Self { self }
    static var defaultEffect: Self { .breathe }

    var category: EffectCategory {
        switch self {
        case .breathe, .candlelight, .slowFade, .fireplace, .campfire, .heartbeat:
            return .ambient
        case .lightning, .tvGlow, .paparazzi, .badBulb, .welding, .fireworks:
            return .cinema
        case .aurora, .cyberpunk, .lavaLamp, .oceanSwell, .sunsetDrift, .spectrum:
            return .color
        case .police, .ambulance, .redAlert, .partyStrobe, .warpCore:
            return .alert
        }
    }

    var requiredMode: LightMode? {
        switch self {
        case .breathe, .candlelight, .slowFade, .heartbeat:
            return nil
        case .fireplace, .lightning, .paparazzi, .badBulb:
            return .cct
        case .campfire, .tvGlow, .welding, .fireworks,
             .aurora, .cyberpunk, .lavaLamp, .oceanSwell, .sunsetDrift, .spectrum,
             .police, .ambulance, .redAlert, .partyStrobe, .warpCore:
            return .rgb
        }
    }

    /// Suggested tick interval (seconds) at 1.0x speed.
    var tickInterval: TimeInterval {
        switch self {
        case .police, .ambulance, .paparazzi, .badBulb, .lightning, .welding, .partyStrobe:
            return 0.22
        case .fireplace, .campfire, .tvGlow, .fireworks, .heartbeat, .redAlert, .warpCore:
            return 0.30
        case .candlelight, .cyberpunk, .spectrum:
            return 0.42
        case .breathe, .slowFade, .aurora, .lavaLamp, .oceanSwell, .sunsetDrift:
            return 0.50
        }
    }

    var systemImage: String {
        switch self {
        case .breathe: return "wind"
        case .candlelight: return "flame"
        case .slowFade: return "waveform.path"
        case .fireplace: return "flame.fill"
        case .campfire: return "flame.circle.fill"
        case .heartbeat: return "heart.fill"
        case .lightning: return "cloud.bolt.fill"
        case .tvGlow: return "tv"
        case .paparazzi: return "camera.fill"
        case .badBulb: return "lightbulb.min"
        case .welding: return "bolt.fill"
        case .fireworks: return "sparkles"
        case .aurora: return "aqi.medium"
        case .cyberpunk: return "cpu"
        case .lavaLamp: return "drop.fill"
        case .oceanSwell: return "water.waves"
        case .sunsetDrift: return "sunset.fill"
        case .spectrum: return "rainbow"
        case .police: return "light.beacon.max.fill"
        case .ambulance: return "cross.fill"
        case .redAlert: return "exclamationmark.triangle.fill"
        case .partyStrobe: return "music.note"
        case .warpCore: return "atom"
        }
    }

    var subtitle: String {
        switch self {
        case .breathe: return "8s calm pulse · current color"
        case .candlelight: return "Warm organic flicker · current color"
        case .slowFade: return "30s cinema swell · current color"
        case .fireplace: return "2500–3100 K crackling hearth"
        case .campfire: return "Molten orange & ember leaps"
        case .heartbeat: return "72 BPM realistic lub-dub pulse"
        case .lightning: return "Dark storm & 9000 K thunderbolts"
        case .tvGlow: return "Flickering cinema screen bounce"
        case .paparazzi: return "Overlapping daylight flashbulbs"
        case .badBulb: return "Failing fluorescent sputter"
        case .welding: return "Electric blue arc & slag glow"
        case .fireworks: return "Multi-color skybursts & decay"
        case .aurora: return "Emerald, teal & violet curtains"
        case .cyberpunk: return "Neon magenta, cyan & UV pulse"
        case .lavaLamp: return "Molten crimson, amber & violet"
        case .oceanSwell: return "Deep navy to sunlit seafoam"
        case .sunsetDrift: return "Golden hour to twilight indigo"
        case .spectrum: return "Smooth 360° rainbow sweep"
        case .police: return "Alternating red & blue strobes"
        case .ambulance: return "Crimson & crisp white flasher"
        case .redAlert: return "Starship klaxon warning sweep"
        case .partyStrobe: return "Beat-synced vibrant club pops"
        case .warpCore: return "Pulsing cyan hyperdrive hum"
        }
    }

    var previewColors: [Color] {
        switch self {
        case .breathe: return [Color(red: 1.0, green: 0.78, blue: 0.42), Color(red: 0.55, green: 0.42, blue: 0.22)]
        case .candlelight: return [Color(red: 1.0, green: 0.68, blue: 0.24), Color(red: 0.95, green: 0.45, blue: 0.12)]
        case .slowFade: return [Color(red: 0.95, green: 0.92, blue: 0.85), Color(red: 0.25, green: 0.28, blue: 0.34)]
        case .fireplace: return [Color(red: 1.0, green: 0.52, blue: 0.12), Color(red: 1.0, green: 0.74, blue: 0.34)]
        case .campfire: return [Color(red: 1.0, green: 0.24, blue: 0.04), Color(red: 1.0, green: 0.60, blue: 0.14)]
        case .heartbeat: return [Color(red: 0.95, green: 0.22, blue: 0.32), Color(red: 0.32, green: 0.08, blue: 0.12)]
        case .lightning: return [Color(red: 0.22, green: 0.30, blue: 0.48), Color(red: 0.86, green: 0.94, blue: 1.0)]
        case .tvGlow: return [Color(red: 0.28, green: 0.66, blue: 1.0), Color(red: 0.85, green: 0.88, blue: 1.0), Color(red: 0.48, green: 0.38, blue: 0.82)]
        case .paparazzi: return [Color(red: 0.35, green: 0.38, blue: 0.44), Color.white]
        case .badBulb: return [Color(red: 0.82, green: 0.92, blue: 0.88), Color(red: 0.24, green: 0.28, blue: 0.26)]
        case .welding: return [Color(red: 0.70, green: 0.92, blue: 1.0), Color(red: 1.0, green: 0.46, blue: 0.12)]
        case .fireworks: return [Color(red: 1.0, green: 0.78, blue: 0.20), Color(red: 1.0, green: 0.20, blue: 0.52), Color(red: 0.12, green: 0.88, blue: 1.0)]
        case .aurora: return [Color(red: 0.10, green: 0.94, blue: 0.54), Color(red: 0.08, green: 0.78, blue: 0.88), Color(red: 0.56, green: 0.26, blue: 0.96)]
        case .cyberpunk: return [Color(red: 1.0, green: 0.08, blue: 0.58), Color(red: 0.0, green: 0.90, blue: 1.0), Color(red: 0.52, green: 0.14, blue: 1.0)]
        case .lavaLamp: return [Color(red: 0.96, green: 0.14, blue: 0.18), Color(red: 1.0, green: 0.56, blue: 0.10), Color(red: 0.64, green: 0.12, blue: 0.78)]
        case .oceanSwell: return [Color(red: 0.04, green: 0.22, blue: 0.64), Color(red: 0.04, green: 0.74, blue: 0.82), Color(red: 0.45, green: 0.95, blue: 0.88)]
        case .sunsetDrift: return [Color(red: 1.0, green: 0.56, blue: 0.14), Color(red: 0.96, green: 0.28, blue: 0.48), Color(red: 0.26, green: 0.20, blue: 0.66)]
        case .spectrum: return [.red, .orange, .yellow, .green, .cyan, .blue, .purple]
        case .police: return [Color(red: 1.0, green: 0.06, blue: 0.12), Color(red: 0.06, green: 0.32, blue: 1.0)]
        case .ambulance: return [Color(red: 1.0, green: 0.08, blue: 0.10), Color.white]
        case .redAlert: return [Color(red: 1.0, green: 0.06, blue: 0.06), Color(red: 0.34, green: 0.02, blue: 0.02)]
        case .partyStrobe: return [Color(red: 1.0, green: 0.18, blue: 0.64), Color(red: 0.12, green: 0.95, blue: 0.42), Color(red: 1.0, green: 0.84, blue: 0.10)]
        case .warpCore: return [Color(red: 0.08, green: 0.82, blue: 1.0), Color(red: 0.18, green: 0.36, blue: 1.0)]
        }
    }

    /// Brightness sample in `0...ceiling` (backwards-compatible entry point for brightness-only tests).
    func brightness(at elapsed: TimeInterval, ceiling: Int) -> Int {
        frame(at: elapsed, ceiling: ceiling).brightness
    }

    /// Full multi-channel frame sample at `elapsed` seconds under `ceiling` brightness (0...100).
    func frame(at elapsed: TimeInterval, ceiling: Int) -> EffectFrame {
        let maximum = min(100, max(0, ceiling))
        guard elapsed.isFinite, elapsed > 0 else {
            return EffectFrame(brightness: maximum, output: initialOutput)
        }
        guard maximum > 0 else {
            return EffectFrame(brightness: 0, output: initialOutput)
        }
        // Wrap arbitrarily large finite timestamps safely inside a 24-hour domain before slot indexing.
        let elapsed = elapsed.truncatingRemainder(dividingBy: 86_400)

        func wave(period: TimeInterval, offset: Double = 0) -> Double {
            let phase = (elapsed + offset).truncatingRemainder(dividingBy: period) / period
            return (1 + cos(phase * 2 * .pi)) / 2
        }

        func hash(_ n: Int) -> Double {
            let x = sin(Double(n) * 127.1 + 311.7) * 43758.5453123
            return x - floor(x)
        }

        func clampBrightness(_ proportion: Double) -> Int {
            min(maximum, max(0, Int((Double(maximum) * min(1, max(0, proportion))).rounded())))
        }

        func snapKelvin(_ value: Double) -> Int {
            let stepped = Int((value / 100).rounded()) * 100
            return min(10000, max(2500, stepped))
        }

        func rgb(_ r: Double, _ g: Double, _ b: Double) -> LightRGB {
            LightRGB(
                red: min(255, max(0, Int(r.rounded()))),
                green: min(255, max(0, Int(g.rounded()))),
                blue: min(255, max(0, Int(b.rounded())))
            )
        }

        func lerpRGB(_ a: (Double, Double, Double), _ b: (Double, Double, Double), t: Double) -> LightRGB {
            let u = min(1, max(0, t))
            return rgb(a.0 + (b.0 - a.0) * u, a.1 + (b.1 - a.1) * u, a.2 + (b.2 - a.2) * u)
        }

        func palette(_ stops: [(Double, Double, Double)], phase: Double) -> LightRGB {
            let p = phase - floor(phase)
            let scaled = p * Double(stops.count)
            let i0 = Int(floor(scaled)) % stops.count
            let i1 = (i0 + 1) % stops.count
            let local = scaled - floor(scaled)
            let smooth = local * local * (3 - 2 * local)
            return lerpRGB(stops[i0], stops[i1], t: smooth)
        }

        func hsvRGB(hueDeg: Double, sat: Double = 1.0) -> LightRGB {
            let h = (hueDeg.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) / 60.0
            let c = sat
            let x = c * (1 - abs(h.truncatingRemainder(dividingBy: 2) - 1))
            let m = 1 - c
            let (r, g, b): (Double, Double, Double)
            switch Int(h) {
            case 0: (r, g, b) = (c, x, 0)
            case 1: (r, g, b) = (x, c, 0)
            case 2: (r, g, b) = (0, c, x)
            case 3: (r, g, b) = (0, x, c)
            case 4: (r, g, b) = (x, 0, c)
            default: (r, g, b) = (c, 0, x)
            }
            return rgb((r + m) * 255, (g + m) * 255, (b + m) * 255)
        }

        switch self {
        // MARK: Ambient & Organic
        case .breathe:
            let p = 0.45 + 0.55 * wave(period: 8)
            return EffectFrame(brightness: clampBrightness(p), output: .brightnessOnly)

        case .candlelight:
            let p = 0.65 + 0.19 * wave(period: 3.1) + 0.11 * wave(period: 5.7) + 0.05 * wave(period: 2.3)
            return EffectFrame(brightness: clampBrightness(p), output: .brightnessOnly)

        case .slowFade:
            let p = 0.15 + 0.85 * wave(period: 30)
            return EffectFrame(brightness: clampBrightness(p), output: .brightnessOnly)

        case .fireplace:
            let slot = Int(elapsed / 0.25)
            let jitter = hash(slot)
            let ember = 0.48 + 0.28 * wave(period: 2.7) + 0.24 * jitter
            let kelvin = snapKelvin(2500 + 600 * (0.4 * wave(period: 4.1) + 0.6 * jitter))
            return EffectFrame(brightness: clampBrightness(ember), output: .cct(kelvin: kelvin))

        case .campfire:
            let slot = Int(elapsed / 0.22)
            let spark = hash(slot + 17)
            let flame = 0.42 + 0.30 * wave(period: 1.9) + 0.28 * spark
            let color = lerpRGB((255, 42, 0), (255, 148, 28), t: 0.35 * wave(period: 3.3) + 0.65 * spark)
            return EffectFrame(brightness: clampBrightness(flame), output: .rgb(color))

        case .heartbeat:
            // 72 BPM -> 0.833s cycle, slowed cleanly into readable BLE cadence (~1.6s dramatic studio pulse)
            let phase = elapsed.truncatingRemainder(dividingBy: 1.6) / 1.6
            let p: Double
            if phase < 0.16 {
                p = 1.0
            } else if phase < 0.30 {
                p = 0.25
            } else if phase < 0.46 {
                p = 0.78
            } else {
                p = 0.12
            }
            return EffectFrame(brightness: clampBrightness(p), output: .brightnessOnly)

        // MARK: Cinema & Practical
        case .lightning:
            // Deterministic storm bursts every ~2.8–4.5s with double-strike flash
            let step = Int(elapsed / 0.20)
            let burstBucket = step / 16
            let localStep = step % 16
            let strikeOffset = Int(hash(burstBucket * 7 + 3) * 8)
            let isMainStrike = localStep == strikeOffset
            let isAfterStrike = localStep == strikeOffset + 2
            let isTail = localStep == strikeOffset + 3
            if isMainStrike {
                return EffectFrame(brightness: maximum, output: .cct(kelvin: 9500))
            } else if isAfterStrike {
                return EffectFrame(brightness: clampBrightness(0.85), output: .cct(kelvin: 8500))
            } else if isTail {
                return EffectFrame(brightness: clampBrightness(0.32), output: .cct(kelvin: 7000))
            } else {
                return EffectFrame(brightness: clampBrightness(0.06), output: .cct(kelvin: 5600))
            }

        case .tvGlow:
            let scene = Int(elapsed / 0.35)
            let r1 = hash(scene * 3 + 11)
            let r2 = hash(scene * 5 + 29)
            let tvPalette: [(Double, Double, Double)] = [
                (80, 155, 255),   // cool broadcast blue
                (170, 215, 255),  // bright daylight scene
                (255, 195, 150),  // warm dialogue cut
                (95, 110, 210),   // night thriller scene
                (120, 210, 235),  // cyan sci-fi scene
            ]
            let color = tvPalette[Int(r1 * Double(tvPalette.count)) % tvPalette.count]
            let level = 0.32 + 0.68 * r2
            return EffectFrame(brightness: clampBrightness(level), output: .rgb(rgb(color.0, color.1, color.2)))

        case .paparazzi:
            let tick = Int(elapsed / 0.18)
            let trigger = hash(tick * 13 + 5)
            if trigger > 0.62 {
                let kelvin = trigger > 0.82 ? 6500 : 5800
                return EffectFrame(brightness: maximum, output: .cct(kelvin: kelvin))
            } else if trigger > 0.45 {
                return EffectFrame(brightness: clampBrightness(0.35), output: .cct(kelvin: 5400))
            } else {
                return EffectFrame(brightness: clampBrightness(0.05), output: .cct(kelvin: 4800))
            }

        case .badBulb:
            let tick = Int(elapsed / 0.20)
            let r = hash(tick * 19 + 41)
            if r < 0.18 {
                return EffectFrame(brightness: 0, output: .cct(kelvin: 4400))
            } else if r < 0.36 {
                return EffectFrame(brightness: clampBrightness(0.28 + 0.25 * r), output: .cct(kelvin: 4000))
            } else {
                return EffectFrame(brightness: clampBrightness(0.86 + 0.14 * r), output: .cct(kelvin: 4600))
            }

        case .welding:
            let tick = Int(elapsed / 0.20)
            let burst = (tick % 14) < 8
            let r = hash(tick * 11 + 7)
            if burst {
                let arc = r > 0.30
                let color = arc ? rgb(185, 232, 255) : rgb(110, 175, 255)
                let level = arc ? (0.78 + 0.22 * r) : 0.25
                return EffectFrame(brightness: clampBrightness(level), output: .rgb(color))
            } else {
                // Cooling orange slag between welds
                let coolPhase = Double(tick % 14 - 8) / 6.0
                let level = max(0.08, 0.38 * (1 - coolPhase))
                return EffectFrame(brightness: clampBrightness(level), output: .rgb(rgb(255, 88, 12)))
            }

        case .fireworks:
            let burstIndex = Int(elapsed / 1.8)
            let local = elapsed.truncatingRemainder(dividingBy: 1.8) / 1.8
            let colors: [(Double, Double, Double)] = [
                (255, 196, 36),   // gold
                (255, 40, 110),   // crimson rose
                (24, 224, 255),   // electric cyan
                (176, 72, 255),   // violet
                (64, 255, 128),   // emerald
            ]
            let c = colors[burstIndex % colors.count]
            let level: Double
            if local < 0.18 {
                level = 0.18 + 0.82 * (local / 0.18) // launch -> burst
            } else if local < 0.72 {
                let decay = (local - 0.18) / 0.54
                let sparkle = 0.75 + 0.25 * hash(Int(elapsed / 0.15) + burstIndex * 31)
                level = max(0.10, (1 - decay * 0.85) * sparkle)
            } else {
                level = 0.04
            }
            return EffectFrame(brightness: clampBrightness(level), output: .rgb(rgb(c.0, c.1, c.2)))

        // MARK: Color & Mood
        case .aurora:
            let stops: [(Double, Double, Double)] = [
                (16, 240, 138),   // emerald curtain
                (12, 200, 225),   // arctic teal
                (92, 68, 255),    // polar indigo
                (164, 52, 240),   // high-altitude violet
                (22, 228, 170),   // mint ribbon
            ]
            let color = palette(stops, phase: elapsed / 18.0)
            let level = 0.58 + 0.42 * wave(period: 7.5)
            return EffectFrame(brightness: clampBrightness(level), output: .rgb(color))

        case .cyberpunk:
            let stops: [(Double, Double, Double)] = [
                (255, 16, 148),   // hot neon magenta
                (0, 228, 255),    // cyber cyan
                (132, 24, 255),   // ultraviolet
                (255, 52, 110),   // synth rose
            ]
            let color = palette(stops, phase: elapsed / 8.0)
            let level = 0.62 + 0.38 * wave(period: 3.2)
            return EffectFrame(brightness: clampBrightness(level), output: .rgb(color))

        case .lavaLamp:
            let stops: [(Double, Double, Double)] = [
                (245, 28, 36),    // deep crimson
                (255, 118, 14),   // molten tangerine
                (255, 178, 32),   // warm amber
                (180, 24, 196),   // rich magenta-violet
            ]
            let color = palette(stops, phase: elapsed / 22.0)
            let level = 0.65 + 0.35 * wave(period: 11.0)
            return EffectFrame(brightness: clampBrightness(level), output: .rgb(color))

        case .oceanSwell:
            let stops: [(Double, Double, Double)] = [
                (8, 54, 168),     // pelagic navy
                (8, 162, 214),    // deep cyan
                (54, 232, 212),   // sunlit seafoam
                (14, 110, 196),   // cobalt surge
            ]
            let color = palette(stops, phase: elapsed / 16.0)
            let level = 0.52 + 0.48 * wave(period: 9.0)
            return EffectFrame(brightness: clampBrightness(level), output: .rgb(color))

        case .sunsetDrift:
            let stops: [(Double, Double, Double)] = [
                (255, 162, 42),   // golden hour
                (255, 92, 54),    // sunset coral
                (224, 48, 116),   // dusk rose
                (76, 46, 176),    // twilight indigo
                (240, 108, 48),   // horizon glow
            ]
            let color = palette(stops, phase: elapsed / 24.0)
            let level = 0.55 + 0.45 * wave(period: 12.0)
            return EffectFrame(brightness: clampBrightness(level), output: .rgb(color))

        case .spectrum:
            let hueDeg = (elapsed / 12.0) * 360.0
            return EffectFrame(brightness: maximum, output: .rgb(hsvRGB(hueDeg: hueDeg, sat: 1.0)))

        // MARK: Sci-Fi & Alert
        case .police:
            // Classic alternating red-red-off / blue-blue-off pattern
            let step = Int(elapsed / 0.22) % 6
            switch step {
            case 0, 1: return EffectFrame(brightness: maximum, output: .rgb(rgb(255, 0, 18)))
            case 2: return EffectFrame(brightness: clampBrightness(0.08), output: .rgb(rgb(255, 0, 18)))
            case 3, 4: return EffectFrame(brightness: maximum, output: .rgb(rgb(0, 56, 255)))
            default: return EffectFrame(brightness: clampBrightness(0.08), output: .rgb(rgb(0, 56, 255)))
            }

        case .ambulance:
            let step = Int(elapsed / 0.24) % 4
            switch step {
            case 0: return EffectFrame(brightness: maximum, output: .rgb(rgb(255, 10, 14)))
            case 1: return EffectFrame(brightness: clampBrightness(0.15), output: .rgb(rgb(255, 10, 14)))
            case 2: return EffectFrame(brightness: maximum, output: .rgb(rgb(255, 255, 255)))
            default: return EffectFrame(brightness: clampBrightness(0.15), output: .rgb(rgb(255, 255, 255)))
            }

        case .redAlert:
            // Urgent rising klaxon ramp + sharp drop
            let phase = elapsed.truncatingRemainder(dividingBy: 2.0) / 2.0
            let level = phase < 0.72 ? (0.12 + 0.88 * (phase / 0.72)) : 0.12
            return EffectFrame(brightness: clampBrightness(level), output: .rgb(rgb(255, 8, 8)))

        case .partyStrobe:
            let beat = Int(elapsed / 0.24)
            let colors: [(Double, Double, Double)] = [
                (255, 24, 148),
                (0, 240, 255),
                (64, 255, 72),
                (255, 212, 16),
                (156, 36, 255),
                (255, 56, 24),
            ]
            let c = colors[beat % colors.count]
            let accent = (beat % 2 == 0) ? 1.0 : 0.65
            return EffectFrame(brightness: clampBrightness(accent), output: .rgb(rgb(c.0, c.1, c.2)))

        case .warpCore:
            let p = 0.35 + 0.65 * (0.72 * wave(period: 2.4) + 0.28 * wave(period: 0.8))
            let color = lerpRGB((18, 88, 255), (86, 232, 255), t: p)
            return EffectFrame(brightness: clampBrightness(p), output: .rgb(color))
        }
    }

    private var initialOutput: EffectOutput {
        switch self {
        case .breathe, .candlelight, .slowFade, .heartbeat:
            return .brightnessOnly
        case .fireplace:
            return .cct(kelvin: 2800)
        case .lightning:
            return .cct(kelvin: 5600)
        case .paparazzi:
            return .cct(kelvin: 5800)
        case .badBulb:
            return .cct(kelvin: 4400)
        case .campfire:
            return .rgb(LightRGB(red: 255, green: 84, blue: 12))
        case .tvGlow:
            return .rgb(LightRGB(red: 95, green: 165, blue: 255))
        case .welding:
            return .rgb(LightRGB(red: 185, green: 232, blue: 255))
        case .fireworks:
            return .rgb(LightRGB(red: 255, green: 196, blue: 36))
        case .aurora:
            return .rgb(LightRGB(red: 16, green: 240, blue: 138))
        case .cyberpunk:
            return .rgb(LightRGB(red: 255, green: 16, blue: 148))
        case .lavaLamp:
            return .rgb(LightRGB(red: 245, green: 28, blue: 36))
        case .oceanSwell:
            return .rgb(LightRGB(red: 8, green: 120, blue: 210))
        case .sunsetDrift:
            return .rgb(LightRGB(red: 255, green: 142, blue: 42))
        case .spectrum:
            return .rgb(LightRGB(red: 255, green: 0, blue: 0))
        case .police:
            return .rgb(LightRGB(red: 255, green: 0, blue: 18))
        case .ambulance:
            return .rgb(LightRGB(red: 255, green: 10, blue: 14))
        case .redAlert:
            return .rgb(LightRGB(red: 255, green: 8, blue: 8))
        case .partyStrobe:
            return .rgb(LightRGB(red: 255, green: 24, blue: 148))
        case .warpCore:
            return .rgb(LightRGB(red: 40, green: 180, blue: 255))
        }
    }
}
