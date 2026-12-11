import Foundation

@main
struct PresetTests {
    static func main() {
        let suite = "io.github.jcpsimmons.molus-mac.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = PresetStore(defaults: defaults)
        precondition(store.allPresets.count == LightPreset.builtIns.count)

        let customPayload = PresetPayload.white(kelvin: 4800, tint: -1, brightness: 62)
        store.save(name: "Podcast Key", payload: customPayload)
        precondition(store.customPresets.count == 1)
        precondition(store.allPresets.first?.name == "Podcast Key")

        // Case-insensitive overwrite keeps a single entry
        let updatedPayload = PresetPayload.rgb(LightRGB(red: 12, green: 200, blue: 255), brightness: 40)
        store.save(name: "podcast key", payload: updatedPayload)
        precondition(store.customPresets.count == 1)
        precondition(store.customPresets[0].payload == updatedPayload)

        // Reload from UserDefaults
        let reloaded = PresetStore(defaults: defaults)
        precondition(reloaded.customPresets.count == 1)
        precondition(reloaded.customPresets[0].payload == updatedPayload)

        // Built-ins cannot be deleted; custom presets can
        reloaded.delete(LightPreset.builtIns[0])
        precondition(reloaded.allPresets.count == LightPreset.builtIns.count + 1)
        reloaded.delete(reloaded.customPresets[0])
        precondition(reloaded.customPresets.isEmpty)

        // StandbyPreferences defaults & persistence
        let prefs = StandbyPreferences(defaults: defaults)
        precondition(prefs.autoConnect == true)
        precondition(prefs.standbyOnSleep == false)
        precondition(prefs.wakeOnUnlock == false)
        precondition(prefs.standbyOnQuit == false)
        precondition(prefs.autoStandby == .off)
        precondition(prefs.liveSync == false)

        prefs.standbyOnSleep = true
        prefs.wakeOnUnlock = true
        prefs.standbyOnQuit = true
        prefs.autoStandby = .thirtyMinutes
        prefs.liveSync = true
        let id = UUID()
        prefs.lastDeviceID = id

        let reloadedPrefs = StandbyPreferences(defaults: defaults)
        precondition(reloadedPrefs.standbyOnSleep == true)
        precondition(reloadedPrefs.wakeOnUnlock == true)
        precondition(reloadedPrefs.standbyOnQuit == true)
        precondition(reloadedPrefs.autoStandby == .thirtyMinutes)
        precondition(reloadedPrefs.liveSync == true)
        precondition(reloadedPrefs.lastDeviceID == id)

        // Turning off standbyOnSleep clears wakeOnUnlock
        reloadedPrefs.standbyOnSleep = false
        precondition(reloadedPrefs.wakeOnUnlock == false)

        print("Preset and standby preference tests passed.")
    }
}
