import AppKit
import SwiftUI

@main
@MainActor
final class AIUsageAppDelegate: NSObject, NSApplicationDelegate {
    private var appState: AppState!
    private var windowManager: WindowManager!

    static func main() {
        let app = NSApplication.shared
        let delegate = AIUsageAppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        self.appState = AppState()
        self.windowManager = WindowManager(appState: appState)
        self.windowManager.start()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        windowManager?.showSettingsWindow(tab: .accounts)
        return true
    }
}
