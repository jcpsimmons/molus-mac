import Foundation
import SwiftUI

enum PresetPayload: Equatable, Codable {
    case white(kelvin: Int, tint: Int, brightness: Double)
    case rgb(LightRGB, brightness: Double)
    case hsi(hue: Double, saturation: Double, brightness: Double)

    var panel: LightPanel {
        switch self {
        case .white: return .white
        case .rgb: return .rgb
        case .hsi: return .color
        }
    }

    var brightness: Double {
        switch self {
        case .white(_, _, let b), .rgb(_, let b), .hsi(_, _, let b): return b
        }
    }

    var subtitle: String {
        let pct = "\(Int(brightness.rounded()))%"
        switch self {
        case .white(let kelvin, let tint, _):
            let k = kelvin.formatted(.number) + " K"
            return tint == 0 ? "\(k) · \(pct)" : "\(k) · \(tint > 0 ? "+\(tint)" : "\(tint)") · \(pct)"
        case .rgb(let rgb, _):
            return "\(rgb.hexString) · \(pct)"
        case .hsi(let hue, let sat, _):
            return "\(Int(hue.rounded()))° · \(Int(sat.rounded()))% · \(pct)"
        }
    }

    var swatchColor: Color {
        switch self {
        case .white(let kelvin, _, _):
            return Color.kelvinColor(Double(kelvin))
        case .rgb(let rgb, _):
            return Color(.sRGB, red: Double(rgb.red) / 255, green: Double(rgb.green) / 255, blue: Double(rgb.blue) / 255)
        case .hsi(let hue, let sat, _):
            return Color(hue: hue / 360, saturation: sat / 100, brightness: 1)
        }
    }
}

struct LightPreset: Identifiable, Equatable, Codable {
    let id: UUID
    var name: String
    var payload: PresetPayload
    var isBuiltIn: Bool

    static let builtIns: [LightPreset] = [
        LightPreset(
            id: UUID(uuidString: "11111111-1111-4111-8111-000000000001")!,
            name: "Studio Key",
            payload: .white(kelvin: 5600, tint: 0, brightness: 75),
            isBuiltIn: true
        ),
        LightPreset(
            id: UUID(uuidString: "11111111-1111-4111-8111-000000000002")!,
            name: "Warm Desk",
            payload: .white(kelvin: 3200, tint: 0, brightness: 45),
            isBuiltIn: true
        ),
        LightPreset(
            id: UUID(uuidString: "11111111-1111-4111-8111-000000000003")!,
            name: "Low Fill",
            payload: .white(kelvin: 4400, tint: 0, brightness: 15),
            isBuiltIn: true
        ),
        LightPreset(
            id: UUID(uuidString: "11111111-1111-4111-8111-000000000004")!,
            name: "Full Daylight",
            payload: .white(kelvin: 5600, tint: 0, brightness: 100),
            isBuiltIn: true
        ),
        LightPreset(
            id: UUID(uuidString: "11111111-1111-4111-8111-000000000005")!,
            name: "Amber Rim",
            payload: .rgb(LightRGB(red: 255, green: 122, blue: 26), brightness: 65),
            isBuiltIn: true
        ),
        LightPreset(
            id: UUID(uuidString: "11111111-1111-4111-8111-000000000006")!,
            name: "Cyber Teal",
            payload: .rgb(LightRGB(red: 0, green: 194, blue: 255), brightness: 60),
            isBuiltIn: true
        ),
    ]
}

final class PresetStore: ObservableObject {
    private static let storageKey = "molus.customPresets.v1"
    private let defaults: UserDefaults

    @Published private(set) var customPresets: [LightPreset] = []

    var allPresets: [LightPreset] {
        customPresets + LightPreset.builtIns
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.storageKey),
           let decoded = try? JSONDecoder().decode([LightPreset].self, from: data) {
            self.customPresets = decoded
        }
    }

    func save(name: String, payload: PresetPayload) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let existing = customPresets.firstIndex(where: { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            customPresets[existing].name = trimmed
            customPresets[existing].payload = payload
        } else {
            customPresets.insert(LightPreset(id: UUID(), name: trimmed, payload: payload, isBuiltIn: false), at: 0)
        }
        persist()
    }

    func delete(_ preset: LightPreset) {
        guard !preset.isBuiltIn else { return }
        customPresets.removeAll { $0.id == preset.id }
        persist()
    }

    private func persist() {
        if let encoded = try? JSONEncoder().encode(customPresets) {
            defaults.set(encoded, forKey: Self.storageKey)
        }
    }
}

extension Color {
    /// Approximate blackbody tint from 2,500 K tungsten amber to 10,000 K cool sky blue.
    static func kelvinColor(_ kelvin: Double) -> Color {
        let clamped = min(10000, max(2500, kelvin))
        let t = (clamped - 2500) / 7500
        if t < 0.42 {
            let u = t / 0.42
            return Color(
                red: 1.0,
                green: 0.64 + 0.34 * u,
                blue: 0.28 + 0.68 * u
            )
        } else {
            let u = (t - 0.42) / 0.58
            return Color(
                red: 1.0 - 0.30 * u,
                green: 0.98 - 0.13 * u,
                blue: 0.96 + 0.04 * u
            )
        }
    }
}
