import AppKit
import SwiftUI
import UserNotifications

enum Status: Equatable {
    case waiting
    case open([String])
    case full
    case notBookableYet(opens: String?)
    case failed(String)
}

@MainActor
final class Store: ObservableObject {
    static let shared = Store()
    static let interval: TimeInterval = 10 * 60

    @Published private(set) var watches: [Watch] = [] {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(watches), forKey: "watches") }
    }
    @Published private(set) var statuses: [UUID: Status] = [:]
    @Published private(set) var checking: Set<UUID> = []
    @Published private(set) var lastChecked: Date?
    @Published private(set) var emailProblem: String?
    @Published private(set) var notificationsOff = false

    private var timer: Timer?
    private var activity: NSObjectProtocol?

    var anyOpen: Bool {
        watches.contains { if !$0.isPast, case .open = statuses[$0.id] { true } else { false } }
    }

    private init() {
        if let data = UserDefaults.standard.data(forKey: "watches"),
           let saved = try? JSONDecoder().decode([Watch].self, from: data) {
            watches = saved
        }
    }

    func start() {
        guard timer == nil else { return }
        // Without this, macOS slows the timer down when the window is closed.
        // The Mac can still go to sleep.
        activity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep, reason: "Checking for campsites")
        timer = Timer.scheduledTimer(withTimeInterval: Self.interval, repeats: true) { _ in
            Task { @MainActor in await Store.shared.tick() }
        }
        Task { await tick() }
    }

    private func tick() async {
        await refreshPermission()
        await checkAll()
    }

    private func refreshPermission() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        notificationsOff = settings.authorizationStatus == .denied
    }

    func add(_ watch: Watch) {
        watches.append(watch)
        Task {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            await refreshPermission()
            await check(watch.id)
        }
    }

    func remove(_ watch: Watch) {
        watches.removeAll { $0.id == watch.id }
        statuses[watch.id] = nil
    }

    func checkAll() async {
        for id in watches.map(\.id) { await check(id) }
    }

    private func check(_ id: UUID) async {
        guard let watch = watches.first(where: { $0.id == id }), !watch.isPast,
              checking.insert(id).inserted
        else { return }
        defer { checking.remove(id) }

        let result: Status
        do {
            switch try await ReserveCalifornia.availability(for: watch) {
            case .sites(let openings): result = openings.isEmpty ? .full : .open(openings)
            case .notBookableYet(let opens): result = .notBookableYet(opens: opens)
            }
        } catch {
            result = .failed(error.localizedDescription)
        }
        // It may have been deleted while we waited
        guard watches.contains(where: { $0.id == id }) else { return }
        statuses[id] = result
        lastChecked = Date()

        switch result {
        case .open(let openings): await alert(id, openings)
        case .full, .notBookableYet: update(id) { $0.notified = false; $0.emailed = false }
        case .waiting, .failed: break
        }
    }

    /// Alerts once per opening. A failed email is retried on the next check.
    private func alert(_ id: UUID, _ openings: [String]) async {
        guard let watch = watches.first(where: { $0.id == id }) else { return }
        let title = "\(watch.parkName) has openings"
        let details = ([watch.summary] + openings).joined(separator: "\n")

        if !watch.notified {
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = details
            content.sound = .default
            content.userInfo = ["url": watch.bookingURL.absoluteString]
            try? await UNUserNotificationCenter.current().add(
                UNNotificationRequest(identifier: id.uuidString, content: content, trigger: nil))
            update(id) { $0.notified = true }
        }
        if Email.isOn && !watch.emailed {
            do {
                try await Email.send(
                    subject: title, body: "\(details)\n\nBook: \(watch.bookingURL.absoluteString)\n")
                update(id) { $0.emailed = true }
                emailProblem = nil
            } catch {
                emailProblem = error.localizedDescription
            }
        }
    }

    private func update(_ id: UUID, _ change: (inout Watch) -> Void) {
        guard let i = watches.firstIndex(where: { $0.id == id }) else { return }
        var watch = watches[i]
        change(&watch)
        if watch != watches[i] { watches[i] = watch }
    }
}
