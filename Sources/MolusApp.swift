import AppKit
import SwiftUI

private final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var light: BluetoothLight?

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let light, light.isEffectRunning else { return .terminateNow }
        light.restoreBeforeQuit { sender.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct MolusApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var light = BluetoothLight()

    var body: some Scene {
        Window("MOLUS Remote", id: "remote") {
            StudioView(light: light)
                .onAppear { delegate.light = light }
        }
        .defaultSize(width: 560, height: 490)
        .windowResizability(.contentMinSize)
    }
}
