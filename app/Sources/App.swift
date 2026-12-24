import AppKit
import SwiftUI
import UserNotifications

@main
struct CampwatchApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var store = Store.shared

    var body: some Scene {
        Window("Campwatch", id: "main") {
            MainView().environmentObject(store)
        }
        .defaultSize(width: 480, height: 420)

        MenuBarExtra("Campwatch", systemImage: store.anyOpen ? "tent.fill" : "tent") {
            MenuContent().environmentObject(store)
        }

        Settings { SettingsView() }
    }
}

struct MenuContent: View {
    @EnvironmentObject var store: Store
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        ForEach(store.watches.filter { !$0.isPast }) { watch in
            if case .open = store.statuses[watch.id] {
                Button("Book \(watch.parkName), \(watch.summary)") { NSWorkspace.shared.open(watch.bookingURL) }
            }
        }
        Button("Open Campwatch") {
            openWindow(id: "main")
            NSApp.activate()
        }
        Button("Check Now") { Task { await store.checkAll() } }
        Divider()
        Button("Quit Campwatch") { NSApp.terminate(nil) }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = self
        Task { @MainActor in Store.shared.start() }
    }

    // Closing the window leaves the app checking from the menu bar
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    // Show alerts even when Campwatch is the frontmost app
    func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions { [.banner, .list, .sound] }

    // Clicking an alert opens the booking page
    func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        let link = response.notification.request.content.userInfo["url"] as? String
        if let link, let url = URL(string: link) { _ = await MainActor.run { NSWorkspace.shared.open(url) } }
    }
}
