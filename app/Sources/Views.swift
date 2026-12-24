import ServiceManagement
import SwiftUI

// In recent SDKs, @State is a macro whose plugin only ships with full Xcode. This names
// the underlying property wrapper, so the command line tools are enough to build.
typealias ViewState<Value> = SwiftUI.State<Value>

struct MainView: View {
    @EnvironmentObject var store: Store
    @ViewState private var adding = false

    var body: some View {
        VStack(spacing: 0) {
            if store.watches.isEmpty {
                ContentUnavailableView {
                    Label("No campsites yet", systemImage: "tent")
                } description: {
                    Text("Pick a park and a date, and Campwatch will tell you when a site opens up.")
                } actions: {
                    Button("Add a Campsite…") { adding = true }.buttonStyle(.borderedProminent)
                }
                .frame(maxHeight: .infinity)
            } else {
                List(store.watches) { WatchRow(watch: $0) }
            }
            Divider()
            footer
        }
        .frame(minWidth: 440, minHeight: 320)
        .toolbar {
            Button { Task { await store.checkAll() } } label: {
                Label("Check Now", systemImage: "arrow.clockwise")
            }
            .help("Check now")
            .disabled(store.watches.isEmpty || !store.checking.isEmpty)
            SettingsLink { Label("Settings", systemImage: "gearshape") }.help("Settings")
            Button { adding = true } label: { Label("Add", systemImage: "plus") }
                .help("Add a campsite")
        }
        .sheet(isPresented: $adding) { AddView() }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 2) {
            if store.notificationsOff {
                HStack(spacing: 4) {
                    Text("Notifications are turned off for Campwatch.").foregroundStyle(.red)
                    Link("Turn On…", destination: URL(
                        string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!)
                }
            }
            if let problem = store.emailProblem {
                Text("Email alert failed: \(problem)").foregroundStyle(.red)
            }
            Text(store.lastChecked.map { "Last checked at \($0.formatted(date: .omitted, time: .shortened)). " } ?? "")
                + Text("Checks every 10 minutes, even with this window closed.")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
    }
}

struct WatchRow: View {
    @EnvironmentObject var store: Store
    let watch: Watch

    private var status: Status { store.statuses[watch.id] ?? .waiting }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(watch.parkName).font(.headline)
                Text(watch.summary).foregroundStyle(.secondary)
                statusText.font(.callout)
            }
            Spacer()
            if store.checking.contains(watch.id) { ProgressView().controlSize(.small) }
            if !watch.isPast, case .open = status {
                Link("Book", destination: watch.bookingURL).buttonStyle(.borderedProminent)
            }
            Button { store.remove(watch) } label: { Image(systemName: "trash") }
                .buttonStyle(.borderless)
                .help("Stop watching")
                .accessibilityLabel("Stop watching \(watch.parkName)")
        }
        .padding(.vertical, 6)
    }

    @ViewBuilder private var statusText: some View {
        if watch.isPast {
            Label("This date has passed", systemImage: "calendar.badge.exclamationmark")
                .foregroundStyle(.secondary)
        } else {
            switch status {
            case .waiting:
                Text("Not checked yet").foregroundStyle(.secondary)
            case .full:
                Label("Nothing available", systemImage: "moon.zzz").foregroundStyle(.secondary)
            case .notBookableYet(let opens):
                Label("Not bookable yet." + (opens.map { " Should open \(Day.pretty($0))." } ?? ""),
                      systemImage: "calendar.badge.clock")
                    .foregroundStyle(.secondary)
            case .failed(let message):
                Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            case .open(let openings):
                VStack(alignment: .leading, spacing: 2) {
                    Label("Available", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    ForEach(openings, id: \.self) { Text($0) }
                }
            }
        }
    }
}

struct AddView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @ViewState private var parks: [Park] = []
    @ViewState private var problem: String?
    @ViewState private var search = ""
    @ViewState private var selected: Int?
    @ViewState private var date = Calendar.current.date(byAdding: .day, value: 30, to: Date())!
    @ViewState private var nights = 1

    private var matches: [Park] {
        search.isEmpty ? parks : parks.filter { $0.name.localizedStandardContains(search) }
    }
    // Only counts if it's still visible in the list
    private var park: Park? { matches.first { $0.id == selected } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add a Campsite").font(.headline)
            TextField("Search parks", text: $search).textFieldStyle(.roundedBorder)
            List(matches, selection: $selected) { Text($0.name) }
                .frame(height: 200)
                .overlay {
                    if let problem {
                        VStack {
                            Text("Couldn't load the park list. \(problem)").multilineTextAlignment(.center)
                            Button("Try Again") { Task { await load() } }
                        }.padding()
                    } else if parks.isEmpty {
                        ProgressView()
                    } else if matches.isEmpty {
                        Text("No parks match “\(search)”").foregroundStyle(.secondary)
                    }
                }
            DatePicker("Arriving", selection: $date, in: Calendar.current.startOfDay(for: Date())...,
                       displayedComponents: .date)
            Stepper("Nights: \(nights)", value: $nights, in: 1...30)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Start Watching") {
                    guard let park else { return }
                    store.add(Watch(placeId: park.id, parkName: park.name,
                                    startDate: Day.string(date), nights: nights))
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(park == nil)
            }
        }
        .padding(20)
        .frame(width: 400)
        .task { await load() }
    }

    private func load() async {
        problem = nil
        do { parks = try await ReserveCalifornia.parks() }
        catch { problem = error.localizedDescription }
    }
}

struct SettingsView: View {
    @ViewState private var atLogin = SMAppService.mainApp.status == .enabled
    @ViewState private var address = Email.address
    @ViewState private var password = ""
    @ViewState private var message = ""
    @ViewState private var busy = false

    private var looksWrong: Bool { !password.isEmpty && !Email.isAppPassword(password) }

    var body: some View {
        Form {
            Section {
                Toggle("Open Campwatch when I log in", isOn: $atLogin)
                    .onChange(of: atLogin) { _, on in
                        guard on != (SMAppService.mainApp.status == .enabled) else { return }
                        do {
                            if on { try SMAppService.mainApp.register() }
                            else { try SMAppService.mainApp.unregister() }
                        } catch {
                            message = error.localizedDescription
                            atLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
            }
            Section {
                Label {
                    Text("Don't use your Gmail password. It won't work.").bold()
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("You need an app password: a separate 16-letter code from Google that lets one app send email for you. To get one:")
                    Text("1. Turn on [2-Step Verification](https://myaccount.google.com/signinoptions/two-step-verification) for your Google account, if it isn't on already.")
                    Text("2. Open Google's [App passwords](https://myaccount.google.com/apppasswords) page and sign in.")
                    Text("3. Type a name, such as Campwatch, and click Create.")
                    Text("4. Copy the 16-letter code and paste it below. Google only shows it once.")
                }
                .font(.callout)
            } header: {
                Text("Also email me (optional)")
            }
            Section {
                TextField("Gmail address", text: $address, prompt: Text(verbatim: "you@gmail.com").foregroundStyle(.tertiary))
                SecureField("16-letter code from Google", text: $password,
                            prompt: Text(Email.isOn ? "Saved" : "abcd efgh ijkl mnop").foregroundStyle(.tertiary))
                if looksWrong {
                    Text("That isn't an app password. It should be exactly 16 letters, with no numbers or symbols. If this is your Gmail password, delete it and follow the steps above.")
                        .font(.callout)
                        .foregroundStyle(.red)
                }
                HStack {
                    Button("Save and Send Test") { save() }
                        .disabled(busy || address.isEmpty || looksWrong || (password.isEmpty && !Email.isOn))
                    if Email.isOn { Button("Turn Off Email", action: turnOff).disabled(busy) }
                }
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    if !message.isEmpty { Text(message) }
                    Text("Alerts are sent from your Gmail address to itself. The code is kept in your Mac's Keychain, and you can delete it on Google's page at any time.")
                }
                .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 420)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func save() {
        busy = true
        message = "Sending a test email…"
        Task {
            defer { busy = false }
            do {
                if !password.isEmpty { try Email.savePassword(password) }
                Email.address = address.trimmingCharacters(in: .whitespacesAndNewlines)
                password = ""
                try await Email.send(subject: "Campwatch test", body: "Email alerts are working.\n")
                message = "Test sent. Check your inbox."
            } catch {
                message = error.localizedDescription
            }
        }
    }

    private func turnOff() {
        try? Email.savePassword("")
        Email.address = ""
        address = ""
        password = ""
        message = "Email alerts are off."
    }
}
