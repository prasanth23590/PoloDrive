import CoreLocation
import CoreMotion
import SwiftUI
import TripCore

struct SettingsView: View {
    @Environment(TripRecorder.self) private var recorder
    @Environment(TripLibrary.self) private var library
    @Environment(\.openURL) private var openURL
    @AppStorage(Appearance.key) private var appearance = Appearance.system
    @AppStorage(SetupStatus.startSeen) private var startSeen: Double = 0
    @AppStorage(SetupStatus.endSeen) private var endSeen: Double = 0
    @AppStorage(CarChoice.key) private var chosen = Car.standard.id
    @AppStorage(TripRecorder.detectKey) private var detects = true
    @State private var shared: SharedFile?
    @State private var exporting = false
    @State private var problem: String?
    @State private var confirmDelete = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink { CarView() } label: { LabeledContent("Your Car", value: Car.with(id: chosen).model) }
                }
                Section {
                    NavigationLink("Set Up CarPlay Automations") { AutomationSetupView() }
                    row("Start Trip last ran", seen(startSeen), good: startSeen > 0)
                    row("End Trip last ran", seen(endSeen), good: endSeen > 0)
                    Toggle("Detect Drives Without CarPlay", isOn: $detects).onChange(of: detects) { recorder.updateGuardian() }
                } header: { Text("Automatic trips") } footer: {
                    Text("Notices a drive after some hundred metres, so its beginning is missing. It also notices taxis: mark those with \u{201C}I wasn\u{2019}t driving\u{201D} in the trip\u{2019}s menu.")
                }
                Section {
                    row("Location", recorder.access.name.capitalized, good: recorder.access == .authorizedAlways)
                    row("Precise location", recorder.precise ? "On" : "Off", good: recorder.precise)
                    row("Motion", recorder.motionAllowed == .authorized ? "On" : "Off", good: recorder.motionAllowed == .authorized)
                    Button("Open iPhone Settings") { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }
                } header: { Text("Permissions") } footer: {
                    Text("Trips that start by themselves need \u{201C}Always\u{201D}. iOS asks again from time to time whether to keep it.")
                }
                Section("Look") {
                    Picker("Appearance", selection: $appearance) { ForEach(Appearance.allCases) { Text($0.title).tag($0) } }
                }
                Section {
                    Button(exporting ? "Preparing\u{2026}" : "Export Everything as JSON", action: export).disabled(exporting)
                    Button("Delete All Trips", role: .destructive) { confirmDelete = true }
                } header: { Text("Data") } footer: {
                    Text("Trips stay on this iPhone. Only the names of places are looked up, with Apple. The export has all trips and positions; share raw motion from a trip\u{2019}s own menu.")
                }
                Section {
                    NavigationLink("Debug") { DebugView() }
                } footer: { Text("PoloDrive \(Bundle.main.version)") }
            }
            .themedList()
            .navigationTitle("Settings")
        }
        .sheet(item: $shared) { ShareSheet(file: $0.url) }
        .alert("Couldn\u{2019}t Export", isPresented: .init(get: { problem != nil }, set: { if !$0 { problem = nil } })) { Button("OK") {} } message: { Text(problem ?? "") }
        .confirmationDialog("Delete all trips?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete All Trips", role: .destructive) { library.deleteAll() }
        } message: { Text("This cannot be undone. A trip that is being recorded now is kept.") }
    }

    private func row(_ title: String, _ value: String, good: Bool) -> some View {
        LabeledContent(title) {
            HStack(spacing: 6) {
                Text(value)
                Image(systemName: good ? "checkmark.circle.fill" : "exclamationmark.circle.fill").foregroundStyle(good ? Color.good : Color.caution).accessibilityHidden(true)
            }
        }
    }

    private func seen(_ time: Double) -> String {
        time > 0 ? Date(timeIntervalSince1970: time).formatted(.dateTime.day().month(.abbreviated).hour().minute()) : "Never"
    }

    private func export() {
        exporting = true
        let store = library.store, url = URL.temporaryDirectory.appending(path: "PoloDrive \(Date.now.formatted(.iso8601.year().month().day())).json")
        Task {
            let result = await Task.detached { Result { try Export.everything(in: store, to: url, now: .now) } }.value
            exporting = false
            switch result {
            case .success: shared = SharedFile(url: url)
            case .failure(let error): problem = error.localizedDescription
            }
        }
    }
}

/// How to make the two automations. Apple moved them in iOS 27, so the steps depend on the iPhone.
struct AutomationSetupView: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        List {
            Section {
                Text("iOS does not start an app because CarPlay connected, but the Shortcuts app can. Make two automations: one starts the trip, one ends it.")
                Button("Open Shortcuts") { if let url = URL(string: "shortcuts://") { openURL(url) } }
            }
            Section("1. When CarPlay connects") { steps(start) }
            Section {
                steps(end)
            } header: { Text("2. When CarPlay disconnects") } footer: {
                Text("If CarPlay drops out and comes back within 3 minutes, the same trip goes on.")
            }
            Section("Check it") {
                steps(["Set Location to \u{201C}Always\u{201D} in Settings > Permissions of this app.",
                       "Lock the iPhone and plug it into the car.",
                       "After the drive, this app\u{2019}s Settings show when both actions last ran."])
            }
            Section("Good to know") {
                Label("Don\u{2019}t close PoloDrive by swiping it away in the app switcher. iOS then may not start it again in the background until you open it.", systemImage: "hand.raised")
                Label("With a free Apple ID the app stops opening after 7 days. Install it again over the old one, with the same Apple ID. Your trips stay. Don\u{2019}t delete the app first.", systemImage: "calendar")
                Label("Nothing appears on the car\u{2019}s screen. A small blue sign on the iPhone shows that location is in use.", systemImage: "car")
            }
        }
        .font(.app(.body))
        .themedList()
        .navigationTitle("CarPlay Automations").navigationBarTitleDisplayMode(.inline)
    }

    private var start: [String] { recipe(action: "Start Trip", when: "Connects") }
    private var end: [String] { recipe(action: "End Trip", when: "Disconnects") }

    private func recipe(action: String, when: String) -> [String] {
        if #available(iOS 27, *) {
            return ["In Shortcuts, make a new shortcut and add the action \u{201C}\(action)\u{201D} from PoloDrive.",
                    "Tap Edit, then Automation, and choose CarPlay. Select \(when) only.",
                    "Tap the info button, then Privacy, and turn on Allow Running When Locked."]
        }
        return ["In Shortcuts, open the Automation tab and tap + to make a personal automation.",
                "Choose CarPlay. Select \(when) only.",
                "Choose Run Immediately, turn off Notify When Run, and tap Next.",
                "Tap New Blank Automation, add the action \u{201C}\(action)\u{201D} from PoloDrive, and tap Done."]
    }

    private func steps(_ texts: [String]) -> some View {
        ForEach(texts.indices, id: \.self) { i in
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("\(i + 1)").font(.app(.subheadline, .bold)).foregroundStyle(Color.accentColor).frame(width: 18)
                Text(texts[i])
            }
            .accessibilityElement(children: .combine)
        }
    }
}
