import Foundation

@main
struct LightPlanTests {
    static func main() {
        let start = LampSnapshot(brightness: 10.25, temperature: 4400, hue: 46,
                                 saturation: 18, tint: 0, mode: .cct)
        let blue = LampDraft(brightness: 10.25, temperature: 4400, hue: 240, saturation: 100, tint: 0)
        let change = LampChange.settings(panel: .color, actual: start, draft: blue)
        precondition(change.operations == [
            .write(.saturation, 100), .write(.hue, 240), .mode(.hsi, 10.25), .preciseBrightness(10.25),
            .read(.saturation), .read(.hue), .read(.brightness), .read(.mode)
        ])
        var seen = start
        seen.hue = 240
        seen.saturation = 100
        precondition(!change.matches(seen))
        seen.mode = .hsi
        precondition(change.matches(seen))
        seen.brightness = 11
        precondition(!change.matches(seen))

        let white = LampDraft(brightness: 10.25, temperature: 5600, hue: 240, saturation: 100, tint: -2)
        let back = LampChange.settings(panel: .white, actual: seen, draft: white)
        precondition(back.operations == [
            .write(.temperature, 5600), .mode(.cct, 10.25), .preciseBrightness(10.25), .write(.tint, -2),
            .read(.temperature), .read(.brightness), .read(.tint), .read(.mode)
        ])
        var legacy = LampSnapshot(brightness: 10.25, temperature: 4400)
        let legacyWhite = LampChange.settings(panel: .white, actual: legacy, draft: white)
        precondition(legacyWhite.operations == [.write(.temperature, 5600), .read(.temperature)])
        precondition(LampChange.settings(panel: .color, actual: legacy, draft: blue).operations.isEmpty)
        legacy.temperature = nil
        let brighter = LampDraft(brightness: 12, temperature: 5600, hue: 240, saturation: 100, tint: -2)
        precondition(LampChange.settings(panel: .white, actual: legacy, draft: brighter).operations ==
                     [.preciseBrightness(12), .read(.brightness)])

        var noMode = start
        noMode.mode = nil
        let unreportedMode = LampChange.settings(panel: .color, actual: noMode, draft: blue)
        precondition(unreportedMode.operations.contains(.mode(.hsi, 10.25)))
        precondition(!unreportedMode.operations.contains(.read(.mode)))
        seen.mode = nil
        seen.brightness = 10.25
        precondition(unreportedMode.matches(seen))
        seen.lastRequestedMode = .hsi
        precondition(LampChange.settings(panel: .white, actual: seen, draft: white).operations.contains(.mode(.cct, 10.25)))
        precondition(!LampChange.settings(panel: .white, actual: LampSnapshot(), draft: white).operations.contains(.mode(.cct, 10.25)))

        let red = LampDraft(brightness: 10.25, temperature: 4400, hue: 360, saturation: 100, tint: 0)
        let redChange = LampChange.settings(panel: .color, actual: start, draft: red)
        seen.mode = .hsi
        seen.hue = 0
        precondition(redChange.matches(seen))
        let gray = LampDraft(brightness: 10.25, temperature: 4400, hue: 313, saturation: 0, tint: 0)
        let grayChange = LampChange.settings(panel: .color, actual: start, draft: gray)
        seen.saturation = 0
        seen.hue = nil
        precondition(grayChange.matches(seen))
        seen.brightness = 10
        let quickDim = LampChange.brightness(10, actual: seen)
        precondition(quickDim.operations == [.write(.brightness, 10), .read(.brightness)])
        precondition(quickDim.matches(seen))
        seen.brightness = nil
        precondition(!quickDim.matches(seen))
        precondition(LampChange.brightness(10, actual: seen).operations.isEmpty)
        precondition(LampChange.settings(panel: .effects, actual: start, draft: blue).operations.isEmpty)

        let green = LightRGB(red: 8, green: 211, blue: 62)
        let rgb = LampDraft(brightness: 10.25, temperature: 4400, hue: 0,
                            saturation: 0, tint: 0, rgb: green)
        // A successful bounded RGB read on this fixture is a prerequisite for any RGB write.
        precondition(LampChange.settings(panel: .rgb, actual: start, draft: rgb).operations.isEmpty)
        var native = start
        native.rgb = LightRGB(red: 0, green: 0, blue: 256)
        precondition(LampChange.settings(panel: .rgb, actual: native, draft: rgb).operations.isEmpty)
        native.rgb = LightRGB(red: 0, green: 0, blue: 255)
        let nativeChange = LampChange.settings(panel: .rgb, actual: native, draft: rgb)
        precondition(nativeChange.operations == [.rgb(green), .mode(.rgb, 10.25), .preciseBrightness(10.25),
                                                .read(.rgb), .read(.brightness), .read(.mode)])
        native.mode = .rgb
        precondition(!nativeChange.matches(native))
        native.rgb = green
        precondition(nativeChange.matches(native))
        precondition(LampChange.settings(panel: .rgb, actual: native, draft: rgb).operations.isEmpty)
        var invalidDraft = rgb
        invalidDraft.rgb = LightRGB(red: -1, green: 20, blue: 30)
        precondition(LampChange.settings(panel: .rgb, actual: native, draft: invalidDraft).operations.isEmpty)
        native.mode = nil
        native.hue = nil
        native.saturation = nil
        let noModeRGB = LampChange.settings(panel: .rgb, actual: native, draft: rgb)
        precondition(noModeRGB.operations == [.rgb(green), .mode(.rgb, 10.25), .preciseBrightness(10.25), .read(.rgb), .read(.brightness)])
        precondition(noModeRGB.matches(native))
        precondition(LampChange.settings(panel: .white, actual: native, draft: white).operations.contains(.mode(.cct, 10.25)))

        // Fixtures reporting mode via 0x1203 (PLX110) verify via .deviceMode rather than 0x100B.
        var plx = start
        plx.modeUsesDeviceQuery = true
        plx.rgb = LightRGB(red: 255, green: 0, blue: 0)
        let plxRGB = LampChange.settings(panel: .rgb, actual: plx, draft: rgb)
        precondition(plxRGB.operations.last == .read(.deviceMode))
        print("Light plan tests passed.")
    }
}
