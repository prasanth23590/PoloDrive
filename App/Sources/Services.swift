import SwiftUI
import TripCore

/// The parts that live as long as the app. Built on first use, because a Shortcuts action can launch the app without any screen.
@MainActor
final class Services {
    static let shared = Services()

    let log: LineLog
    let store: TripStore
    let library: TripLibrary
    let recorder: TripRecorder
    private var launched = false

    private init() {
        let root = Self.folder
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        log = LineLog(url: root.appending(path: "state.log"))
        store = TripStore(folder: root.appending(path: "Trips"))
        library = TripLibrary(store: store, log: log, file: root.appending(path: "Index.store"))
        recorder = TripRecorder(store: store, log: log, library: library)
    }

    /// Application Support is kept when a new version is installed over the old one.
    private static var folder: URL {
        #if DEBUG
        if Demo.isOn { return Demo.folder }
        #endif
        return URL.applicationSupportDirectory.appending(path: "PoloDrive")
    }

    /// Safe to call more than once. An interrupted trip must be picked up before a new one can start.
    func launch(_ reason: String) {
        guard !launched else { return }
        launched = true
        let state = switch UIApplication.shared.applicationState { case .active: "active"; case .inactive: "inactive"; default: "background" }
        log.add("LAUNCH by \(reason), \(state), iOS \(UIDevice.current.systemVersion), version \(Bundle.main.version)")
        #if DEBUG
        Demo.fill(store)
        #endif
        recorder.recover()
        recorder.updateGuardian()
        library.sync()
    }
}

extension Bundle {
    var version: String { "\(infoDictionary?["CFBundleShortVersionString"] ?? "?") (\(infoDictionary?["CFBundleVersion"] ?? "?"))" }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        Appearance.styleBars()
        Services.shared.launch(options?[.location] == nil ? "iOS" : "a location event")
        return true
    }

    func applicationWillTerminate(_ application: UIApplication) { Services.shared.recorder.willTerminate() }
    func applicationDidReceiveMemoryWarning(_ application: UIApplication) { Services.shared.log.add("MEMORY warning") }
}

@main
struct PoloDriveApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(Services.shared.recorder)
                .environment(Services.shared.library)
                .modelContainer(Services.shared.library.container)
        }
        .onChange(of: phase) { _, now in
            guard now == .active else { return }
            Task { await Services.shared.library.findPlaces() }
        }
    }
}
