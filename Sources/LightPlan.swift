import Foundation

enum LightPanel: String, CaseIterable {
    case white, color, rgb, effects

    var title: String {
        switch self {
        case .white: return "White"
        case .color: return "HSI"
        case .rgb: return "RGB"
        case .effects: return "Effects"
        }
    }

    var systemImage: String {
        switch self {
        case .white: return "sun.max"
        case .color: return "paintpalette"
        case .rgb: return "slider.horizontal.3"
        case .effects: return "sparkles"
        }
    }
}

enum LampOperation: Equatable {
    case read(LightCommand)
    case write(LightCommand, Int)
    case preciseBrightness(Double)
    case rgb(LightRGB)
    case mode(LightMode, Double)

    var command: LightCommand {
        switch self {
        case .read(let command), .write(let command, _): return command
        case .preciseBrightness: return .brightness
        case .rgb: return .rgb
        case .mode: return .mode
        }
    }
}

struct LampSnapshot {
    var brightness: Double?
    var temperature: Int?
    var hue: Double?
    var saturation: Double?
    var tint: Int?
    var mode: LightMode?
    var modeUsesDeviceQuery: Bool = false
    var power: Bool?
    var battery: PowerSource?
    var firmware: String?
    var rgb: LightRGB?
    // Session-local intent for fixtures that expose HSI values but omit the mode reply.
    var lastRequestedMode: LightMode?
}

struct LampDraft {
    let brightness: Double
    let temperature: Double
    let hue: Double
    let saturation: Double
    let tint: Double
    var rgb: LightRGB? = nil
}

struct LampChange {
    private(set) var operations: [LampOperation] = []
    private var expected = LampSnapshot()

    func matches(_ snapshot: LampSnapshot) -> Bool {
        if let brightness = expected.brightness, !Self.close(snapshot.brightness, to: brightness) { return false }
        if let temperature = expected.temperature, snapshot.temperature != temperature { return false }
        if let saturation = expected.saturation, !Self.close(snapshot.saturation, to: saturation) { return false }
        if let hue = expected.hue, (expected.saturation ?? 100) > 0.05 {
            guard let actual = snapshot.hue, Self.hueDistance(actual, hue) <= 0.05 else { return false }
        }
        if let tint = expected.tint, snapshot.tint != tint { return false }
        if let rgb = expected.rgb, snapshot.rgb != rgb { return false }
        if let mode = expected.mode, snapshot.mode != mode { return false }
        return true
    }

    static func brightness(_ goal: Int, actual: LampSnapshot) -> LampChange {
        guard actual.brightness != nil, (0...100).contains(goal) else { return LampChange() }
        var change = LampChange()
        change.operations = [.write(.brightness, goal), .read(.brightness)]
        change.expected.brightness = Double(goal)
        return change
    }

    static func settings(panel: LightPanel, actual: LampSnapshot, draft: LampDraft) -> LampChange {
        guard let currentBrightness = actual.brightness, (0...100).contains(draft.brightness) else {
            return LampChange()
        }
        switch panel {
        case .effects:
            return LampChange()
        case .rgb:
            guard let previous = actual.rgb, previous.isValid,
                  let chosen = draft.rgb, chosen.isValid else { return LampChange() }
            if chosen == previous && actual.mode == .rgb {
                return brightnessEdit(from: currentBrightness, to: draft.brightness)
            }
            var change = LampChange()
            change.operations = [.rgb(chosen), .mode(.rgb, draft.brightness), .preciseBrightness(draft.brightness),
                                 .read(.rgb), .read(.brightness)]
            change.expected.rgb = chosen
            change.expected.brightness = draft.brightness
            change.verifyModeIfReadable(.rgb, actual: actual)
            return change
        case .color:
            guard let hue = actual.hue, let saturation = actual.saturation,
                  (0...360).contains(draft.hue), (0...100).contains(draft.saturation) else { return LampChange() }
            let desiredHue = Int(draft.hue.rounded())
            let desiredSaturation = Int(draft.saturation.rounded())
            let needsMode = actual.mode != .hsi
            let colorEdited = abs(draft.saturation - saturation) > 0.001
                || (desiredSaturation > 0 && hueDistance(hue, draft.hue) > 0.001)
            guard needsMode || colorEdited else {
                return brightnessEdit(from: currentBrightness, to: draft.brightness)
            }

            var change = LampChange()
            change.operations = [.write(.saturation, desiredSaturation), .write(.hue, desiredHue),
                                 .mode(.hsi, draft.brightness), .preciseBrightness(draft.brightness),
                                 .read(.saturation), .read(.hue), .read(.brightness)]
            change.expected.hue = Double(desiredHue)
            change.expected.saturation = Double(desiredSaturation)
            change.expected.brightness = draft.brightness
            change.verifyModeIfReadable(.hsi, actual: actual)
            return change
        case .white:
            return whiteSettings(actual: actual, draft: draft, currentBrightness: currentBrightness)
        }
    }

    private static func whiteSettings(actual: LampSnapshot, draft: LampDraft,
                                      currentBrightness: Double) -> LampChange {
        guard let currentTemperature = actual.temperature else {
            return brightnessEdit(from: currentBrightness, to: draft.brightness)
        }
        guard (2500...10000).contains(draft.temperature),
              actual.tint == nil || (-10...10).contains(draft.tint) else { return LampChange() }
        let desiredTemperature = Int((draft.temperature / 100).rounded()) * 100
        let temperatureEdited = abs(draft.temperature - Double(currentTemperature)) > 0.001
        let knownMode = actual.mode ?? actual.lastRequestedMode
        let canSelectMode = knownMode != nil || actual.rgb?.isValid == true
            || (actual.hue != nil && actual.saturation != nil)
        let needsMode = canSelectMode && knownMode != .cct
        var change = LampChange()
        // A reported intermediate Kelvin value can be retained when switching back to white.
        if temperatureEdited || (needsMode && currentTemperature == desiredTemperature) {
            change.operations.append(.write(.temperature, desiredTemperature))
            change.expected.temperature = desiredTemperature
        }
        if needsMode {
            change.operations.append(.mode(.cct, draft.brightness))
            change.operations.append(.preciseBrightness(draft.brightness))
            change.expected.brightness = draft.brightness
        } else if abs(currentBrightness - draft.brightness) > 0.001 {
            change.operations.append(.preciseBrightness(draft.brightness))
            change.expected.brightness = draft.brightness
        }
        if let currentTint = actual.tint, abs(draft.tint - Double(currentTint)) > 0.001 {
            let desired = Int(draft.tint.rounded())
            change.operations.append(.write(.tint, desired))
            change.expected.tint = desired
        }
        if change.expected.temperature != nil { change.operations.append(.read(.temperature)) }
        if change.expected.brightness != nil { change.operations.append(.read(.brightness)) }
        if change.expected.tint != nil { change.operations.append(.read(.tint)) }
        if needsMode { change.verifyModeIfReadable(.cct, actual: actual) }
        return change
    }

    private static func brightnessEdit(from original: Double, to desired: Double) -> LampChange {
        guard abs(original - desired) > 0.001 else { return LampChange() }
        var change = LampChange()
        change.operations = [.preciseBrightness(desired), .read(.brightness)]
        change.expected.brightness = desired
        return change
    }

    private mutating func verifyModeIfReadable(_ mode: LightMode, actual: LampSnapshot) {
        guard actual.mode != nil else { return }
        operations.append(.read(actual.modeUsesDeviceQuery ? .deviceMode : .mode))
        expected.mode = mode
    }

    private static func close(_ actual: Double?, to target: Double) -> Bool {
        guard let actual else { return false }
        return abs(actual - target) <= 0.05
    }

    private static func hueDistance(_ lhs: Double, _ rhs: Double) -> Double {
        let distance = abs(lhs - rhs).truncatingRemainder(dividingBy: 360)
        return min(distance, 360 - distance)
    }
}
