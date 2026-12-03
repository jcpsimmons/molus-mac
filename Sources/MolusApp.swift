import AppKit
import SwiftUI

private final class AppDelegate: NSObject, NSApplicationDelegate {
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
        }
        .windowResizability(.contentSize)
    }
}
