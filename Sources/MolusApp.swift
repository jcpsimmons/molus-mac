import AppKit
import SwiftUI

private final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var light: BluetoothLight?
    var reopenMainWindow: (() -> Void)?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.appearance = NSAppearance(named: .darkAqua)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let light else { return .terminateNow }
        let needsWork = light.isEffectRunning
            || (light.preferences.standbyOnQuit && light.isConnected && light.hasReading && !light.isInStandby)
        guard needsWork else { return .terminateNow }
        light.prepareForQuit { sender.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            reopenMainWindow?()
        }
        return true
    }
}

private struct MenuBarContent: View {
    @ObservedObject var light: BluetoothLight
    @ObservedObject var presets: PresetStore
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading) {
            Text(light.connectedDeviceName ?? "MOLUS X100 RGB")
                .font(.headline)
            Text(light.liveSummary)
                .font(.caption)
                .foregroundStyle(.secondary)

            Divider()

            if light.isConnected {
                Button(light.isInStandby ? "Wake Light" : "Put in Standby") {
                    light.toggleStandby()
                }
                .disabled(!light.canStandby || light.isBusy)

                Divider()

                Menu("Quick Brightness") {
                    ForEach([10, 25, 50, 75, 100], id: \.self) { level in
                        Button("\(level)%") {
                            light.setBrightnessImmediate(level)
                        }
                    }
                }
                .disabled(!light.effectReady || light.isBusy)

                Menu("Presets") {
                    ForEach(presets.allPresets) { preset in
                        Button("\(preset.name)  (\(preset.payload.subtitle))") {
                            light.applyPreset(preset)
                        }
                    }
                }
                .disabled(!light.hasReading || light.isBusy || light.isEffectRunning)

                Menu("Effects") {
                    if light.isEffectRunning {
                        Button("Stop \(light.selectedEffect.rawValue)") {
                            light.stopEffect()
                        }
                        Divider()
                    }
                    ForEach(EffectCategory.allCases) { category in
                        Menu(category.rawValue) {
                            ForEach(LightEffect.allCases.filter { $0.category == category }) { effect in
                                Button(effect.rawValue) {
                                    light.startEffect(effect)
                                }
                                .disabled(!light.canRunEffect(effect))
                            }
                        }
                    }
                }
                .disabled(!light.effectReady || (light.isBusy && !light.isEffectRunning))
            } else {
                Button(light.isScanning ? "Scanning…" : "Scan & Connect") {
                    if light.selectedID != nil {
                        light.connect()
                    } else {
                        light.scan()
                    }
                }
                .disabled(light.isScanning || light.isBusy)
            }

            Divider()

            Button("Open Studio Window") {
                openWindow(id: "remote")
                NSApp.activate(ignoringOtherApps: true)
            }

            Button("Quit MOLUS Remote") {
                NSApp.terminate(nil)
            }
            .keyboardShortcut("q")
        }
    }
}

@main
struct MolusApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var light = BluetoothLight()
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("MOLUS Remote", id: "remote") {
            StudioView(light: light)
                .onAppear {
                    delegate.light = light
                    delegate.reopenMainWindow = {
                        openWindow(id: "remote")
                        NSApp.activate(ignoringOtherApps: true)
                    }
                }
        }
        .defaultSize(width: 620, height: 620)
        .windowResizability(.contentMinSize)
        .commands {
            CommandMenu("Light") {
                Button(light.isInStandby ? "Wake Light" : "Put in Standby") {
                    light.toggleStandby()
                }
                .keyboardShortcut("p", modifiers: [.command, .shift])
                .disabled(!light.canStandby || light.isBusy)

                Button("Dim to 10%") {
                    light.dimToTen()
                }
                .keyboardShortcut("1", modifiers: [.command, .shift])
                .disabled(!light.effectReady || light.isBusy)

                Divider()

                Menu("Apply Preset") {
                    ForEach(light.presets.allPresets) { preset in
                        Button("\(preset.name) — \(preset.payload.subtitle)") {
                            light.applyPreset(preset)
                        }
                    }
                }
                .disabled(!light.isConnected || !light.hasReading || light.isBusy || light.isEffectRunning)

                Menu("Effects") {
                    if light.isEffectRunning {
                        Button("Stop \(light.selectedEffect.rawValue)") {
                            light.stopEffect()
                        }
                        Divider()
                    }
                    ForEach(EffectCategory.allCases) { category in
                        Menu(category.rawValue) {
                            ForEach(LightEffect.allCases.filter { $0.category == category }) { effect in
                                Button(effect.rawValue) {
                                    light.startEffect(effect)
                                }
                                .disabled(!light.canRunEffect(effect))
                            }
                        }
                    }
                }
                .disabled(!light.effectReady || (light.isBusy && !light.isEffectRunning))

                Divider()

                Toggle("Standby on Mac Sleep/Lock", isOn: Binding(
                    get: { light.preferences.standbyOnSleep },
                    set: { light.preferences.standbyOnSleep = $0 }
                ))
                Toggle("Standby on Quit", isOn: Binding(
                    get: { light.preferences.standbyOnQuit },
                    set: { light.preferences.standbyOnQuit = $0 }
                ))
                Toggle("Live Slider Sync", isOn: Binding(
                    get: { light.preferences.liveSync },
                    set: { light.preferences.liveSync = $0 }
                ))
            }
        }

        MenuBarExtra {
            MenuBarContent(light: light, presets: light.presets)
        } label: {
            Image(systemName: menuBarIcon)
                .accessibilityLabel("MOLUS Remote")
        }
    }

    private var menuBarIcon: String {
        guard light.isConnected else { return "lightbulb.slash" }
        return light.isInStandby ? "moon.zzz.fill" : "lightbulb.fill"
    }
}
