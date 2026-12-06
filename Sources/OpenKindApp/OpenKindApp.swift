import AppKit
import OpenKindCore
import SwiftUI

@main
struct OpenKindApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel()
    @State private var updater = UpdateController()

    var body: some Scene {
        Window("OpenKind", id: "main") {
            RootView()
                .environment(model)
                .environment(updater)
        }
        .defaultSize(width: 1080, height: 700)
        .commands {
            OpenKindCommands(model: model, updater: updater)
        }

        Settings {
            SettingsView()
                .environment(model)
                .environment(updater)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    @MainActor func applicationWillFinishLaunching(_ notification: Notification) {
        Preferences.applyAtLaunch()
    }

    /// OpenKind has one window; closing it ends the session.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
