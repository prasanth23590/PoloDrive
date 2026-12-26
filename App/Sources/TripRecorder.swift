import CoreLocation
import CoreMotion
import Observation
import TripCore
import UIKit

/// Runs the sensors and writes what they say. When a trip starts and ends is decided by `TripState`, which is tested without a phone.
@MainActor @Observable
final class TripRecorder: NSObject {
    private(set) var current: TripInfo?
    private(set) var access = CLAuthorizationStatus.notDetermined
    private(set) var precise = true
    /// Why a trip was not recorded. Kept until the driver has seen it, because it happens while nobody looks.
    var problem = UserDefaults.standard.string(forKey: "recorder.problem") {
        didSet { UserDefaults.standard.set(problem, forKey: "recorder.problem") }
    }

    // These change many times a second. Screens that show them ask on their own clock.
    @ObservationIgnored private(set) var route = Route()
    @ObservationIgnored private(set) var lastFix: LocationSample?
    @ObservationIgnored private(set) var lastMotion: MotionSample?
    var phase: TripState.Phase { state.phase }

    @ObservationIgnored private let store: TripStore
    @ObservationIgnored private let log: LineLog
    @ObservationIgnored private let library: TripLibrary
    @ObservationIgnored private var state = TripState()
    @ObservationIgnored private let manager = CLLocationManager()
    /// Lets iOS launch the app again if it is ended during a trip. Its rough positions are not used.
    @ObservationIgnored private let guardian = CLLocationManager()
    @ObservationIgnored private let sensors = CMMotionManager()
    @ObservationIgnored private var background: CLBackgroundActivitySession?
    @ObservationIgnored private var clock: Task<Void, Never>?
    @ObservationIgnored private var newFixes: [LocationSample] = []
    @ObservationIgnored private var newMotion: [MotionSample] = []
    @ObservationIgnored private var lastWrite = Date.distantPast
    @ObservationIgnored private var writeFailed = false
    /// Trips whose summary is being worked out, so that recovery does not touch them.
    @ObservationIgnored private var closing: Set<UUID> = []
    @ObservationIgnored private var bootTime = 0.0
    /// iOS reports the kind of access a moment after launch.
    @ObservationIgnored private var accessKnown = false

    init(store: TripStore, log: LineLog, library: TripLibrary) {
        self.store = store
        self.log = log
        self.library = library
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.activityType = .automotiveNavigation
        manager.pausesLocationUpdatesAutomatically = false
        guardian.delegate = self
        access = manager.authorizationStatus
        precise = manager.accuracyAuthorization == .fullAccuracy
        UIDevice.current.isBatteryMonitoringEnabled = true
        // After a restart of the iPhone, files open only once it has been unlocked.
        NotificationCenter.default.addObserver(forName: UIApplication.protectedDataDidBecomeAvailableNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.recover()
                self?.library.sync()
            }
        }
    }

    // MARK: signals

    /// Returns false if nothing can be recorded.
    @discardableResult
    func start(_ source: TripSource) -> Bool {
        log.add("SIGNAL start, \(source.rawValue), \(phaseName), location \(access.name)\(precise ? "" : ", not precise")")
        let onScreen = UIApplication.shared.applicationState != .background
        guard current != nil || access == .authorizedAlways || (access == .authorizedWhenInUse && onScreen) else {
            let time = Date.now.formatted(date: .abbreviated, time: .shortened)
            problem = "A trip could not be recorded (\(time)). \(access == .authorizedWhenInUse ? "Location access must be \u{201C}Always\u{201D} for trips that start by themselves." : "Location access is off.")"
            return false
        }
        handle(.start(source))
        return current != nil
    }

    func end(_ source: TripSource) {
        log.add("SIGNAL end, \(source.rawValue), \(phaseName)")
        handle(.end(source))
    }

    /// For the Shortcuts action, which may have launched the app a moment ago.
    func waitForAccess() async {
        for _ in 0..<20 where !accessKnown { try? await Task.sleep(for: .milliseconds(100)) }
    }

    /// For the Shortcuts action: stays until GPS has answered. Until then iOS may put the app back to sleep as soon as the action is over.
    func waitForFirstFix(since start: Date) async {
        while Date.now.timeIntervalSince(start) < 15, current != nil {
            if let lastFix, lastFix.time >= start { return log.add("FIRST position after \(Int(Date.now.timeIntervalSince(start))) s, accuracy \(Int(lastFix.horizontalAccuracy)) m") }
            try? await Task.sleep(for: .milliseconds(250))
        }
        log.add("NO position within \(Int(Date.now.timeIntervalSince(start))) s")
    }

    private func handle(_ signal: TripState.Signal) {
        for effect in state.handle(signal, at: .now) {
            switch effect {
            case .begin(let source, let time): begin(source, at: time)
            case .finish(let time, let reason): finish(at: time, reason)
            }
        }
        // Remembered on disk, so that a trip that is cut off now still ends at the right moment.
        var since: Date?
        if case .ending(let date) = state.phase { since = date }
        if var info = current, info.endingSince != since {
            info.endingSince = since
            current = info
            log.add(since == nil ? "CONTINUES after a short disconnect" : "ENDING unless CarPlay returns within 3 minutes")
            do { try store.save(info) } catch { log.add("ERROR saving the trip: \(error)") }
        }
    }

    // MARK: trips

    private func begin(_ source: TripSource, at time: Date) {
        do {
            let info = try store.begin(source, at: time, car: CarChoice.id)
            current = info
            route = Route()
            log.add("BEGIN \(info.id), battery \(battery)")
            startSensors()
        } catch {
            state = TripState()
            log.add("ERROR a trip could not begin: \(error)")
            problem = "A trip could not be recorded: \(error.localizedDescription)"
        }
    }

    private func finish(at end: Date, _ reason: EndReason) {
        guard let info = current else { return }
        write()
        stopSensors()
        current = nil
        log.add("FINISH \(reason.rawValue), battery \(battery)")
        close(info, at: end, reason)
    }

    /// Works out the summary away from the main thread, and asks iOS for the time to do so.
    private func close(_ info: TripInfo, at end: Date, _ reason: EndReason) {
        closing.insert(info.id)
        let store = store, task = UIApplication.shared.beginBackgroundTask(withName: "Close trip")
        Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) { Result { try store.finish(info, at: end, reason) } }.value
            self?.closed(info, result)
            UIApplication.shared.endBackgroundTask(task)
        }
    }

    private func closed(_ info: TripInfo, _ result: Result<TripStore.Outcome, Error>) {
        closing.remove(info.id)
        switch result {
        case .success(.kept(let trip)):
            let s = trip.summary ?? TripSummary()
            log.add("SAVED \(Int(s.distance)) m, \(Int(trip.duration)) s, \(s.fixes) positions, \(s.rejected) rejected, \(s.gaps.count) gaps")
            for gap in s.gaps { log.add("GAP \(gap.cause.rawValue), \(Int(gap.duration)) s from \(gap.start.formatted(.iso8601))") }
            library.add(trip)
        case .success(.tooShort(let s)):
            log.add("DISCARDED, too short: \(Int(s.distance)) m, \(s.fixes) positions, \(s.rejected) rejected")
        case .failure(let error):
            log.add("ERROR closing the trip, will try again at the next launch: \(error)")
        }
    }

    /// Picks up a trip that was cut off because iOS or the driver closed the app.
    func recover() {
        guard current == nil else { return }
        let open = store.all().filter { $0.end == nil && !closing.contains($0.id) }
        for (i, info) in open.enumerated() {
            guard let fixes = try? store.fixes(info) else { log.add("LOCKED, trip \(info.id) waits for the iPhone to be unlocked"); continue }
            var restored = TripState(restoring: info.start, endingSince: info.endingSince, locations: fixes)
            log.add("RECOVER \(info.id), \(fixes.count) positions, last \(fixes.last.map { "\(Int(Date.now.timeIntervalSince($0.time))) s ago" } ?? "none")")
            // Only the newest can still be going on.
            if case .finish(let end, let reason)? = restored.handle(.tick, at: i == 0 ? .now : .distantFuture).first {
                close(info, at: end, reason)
            } else {
                state = restored
                current = info
                route = Route(fixes)
                log.add("CONTINUES")
                startSensors()
            }
        }
    }

    func willTerminate() {
        write()
        log.add("TERMINATED, \(phaseName)")
    }

    // MARK: sensors

    private func startSensors() {
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        // iOS accepts a new session only from the foreground. With "Always" access it is not needed.
        if UIApplication.shared.applicationState != .background { background = CLBackgroundActivitySession() }
        manager.startUpdatingLocation()
        if access == .authorizedAlways { guardian.startMonitoringSignificantLocationChanges() }
        if sensors.isDeviceMotionAvailable {
            sensors.deviceMotionUpdateInterval = 1.0 / 25
            sensors.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
                guard let data else { return }
                MainActor.assumeIsolated { self?.add(data) }
            }
        } else { log.add("MOTION sensors are not available") }
        clock?.cancel()
        clock = Task { [weak self] in
            // GPS may be silent, for example underground. The trip must still end.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15))
                guard !Task.isCancelled, let self else { return }
                self.write()
                self.handle(.tick)
            }
        }
    }

    private func stopSensors() {
        clock?.cancel()
        clock = nil
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
        guardian.stopMonitoringSignificantLocationChanges()
        sensors.stopDeviceMotionUpdates()
        background?.invalidate()
        background = nil
        lastFix = nil
        lastMotion = nil
    }

    private func add(_ location: CLLocation) {
        guard current != nil else { return }
        let fix = LocationSample(location)
        if lastFix == nil { log.add("GPS first: \(location.describe)") }
        if let lastFix, fix.time.timeIntervalSince(lastFix.time) > 10 { log.add("SILENCE, no position for \(Int(fix.time.timeIntervalSince(lastFix.time))) s") }
        lastFix = fix
        newFixes.append(fix)
        route.add(fix)
        state.add(fix)
        if Date.now.timeIntervalSince(lastWrite) > 5 { write() }
        handle(.tick)
    }

    private func add(_ m: CMDeviceMotion) {
        guard current != nil else { return }
        // The sensors count seconds since the iPhone was started. Follow the clock if it is set, but not its small corrections.
        let boot = Date.now.timeIntervalSince1970 - ProcessInfo.processInfo.systemUptime
        if abs(boot - bootTime) > 0.5 { bootTime = boot }
        let sample = MotionSample(time: Date(timeIntervalSince1970: bootTime + m.timestamp),
                                  acceleration: Vector3(m.userAcceleration.x, m.userAcceleration.y, m.userAcceleration.z),
                                  gravity: Vector3(m.gravity.x, m.gravity.y, m.gravity.z),
                                  rotation: Vector3(m.rotationRate.x, m.rotationRate.y, m.rotationRate.z))
        lastMotion = sample
        newMotion.append(sample)
    }

    /// Every few seconds, so that a crash costs no more than that. What cannot be written stays in memory for the next try.
    private func write() {
        guard let current, !newFixes.isEmpty || !newMotion.isEmpty else { return }
        lastWrite = .now
        do {
            try store.append(newFixes, newMotion, to: current.id)
            newFixes.removeAll(keepingCapacity: true)
            newMotion.removeAll(keepingCapacity: true)
            if writeFailed { writeFailed = false; log.add("WRITING works again") }
        } catch {
            if !writeFailed { writeFailed = true; log.add("ERROR writing samples: \(error)") }
        }
    }

    // MARK: access

    func askForAccess() {
        if access == .notDetermined { manager.requestWhenInUseAuthorization() } else { manager.requestAlwaysAuthorization() }
    }

    private var phaseName: String { switch state.phase { case .idle: "idle"; case .recording: "recording"; case .ending: "ending" } }
    private var battery: String {
        let device = UIDevice.current
        return device.batteryLevel < 0 ? "unknown" : "\(Int((device.batteryLevel * 100).rounded())) %\(device.batteryState == .unplugged ? "" : ", plugged in")"
    }
}

extension TripRecorder: CLLocationManagerDelegate {
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        MainActor.assumeIsolated { if manager === self.manager { locations.forEach(add) } }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // "Unknown" only means "not yet".
        guard (error as? CLError)?.code != .locationUnknown else { return }
        MainActor.assumeIsolated { log.add("LOCATION error: \(error.localizedDescription)") }
    }
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated {
            guard manager === self.manager else { return }
            let status = manager.authorizationStatus, full = manager.accuracyAuthorization == .fullAccuracy
            if status != access || full != precise { log.add("ACCESS location \(status.name), \(full ? "precise" : "not precise")") }
            access = status
            precise = full
            accessKnown = true
            if current != nil, status == .authorizedAlways { guardian.startMonitoringSignificantLocationChanges() }
        }
    }
}

private extension CLLocation {
    var describe: String {
        "accuracy \(horizontalAccuracy) m, speed \(speed) \u{00B1} \(speedAccuracy) m/s, course \(course) \u{00B1} \(courseAccuracy), \(Int(Date.now.timeIntervalSince(timestamp))) s old"
    }
}

extension LocationSample {
    init(_ l: CLLocation) {
        #if targetEnvironment(simulator)
        // Simulated drives come with a speed but without its accuracy. On an iPhone that means "invalid", so this must stay in the simulator.
        let speedAccuracy = l.speed >= 0 && l.speedAccuracy < 0 ? 1 : l.speedAccuracy
        #else
        let speedAccuracy = l.speedAccuracy
        #endif
        self.init(time: l.timestamp, latitude: l.coordinate.latitude, longitude: l.coordinate.longitude, altitude: l.altitude, speed: l.speed, course: l.course,
                  horizontalAccuracy: l.horizontalAccuracy, verticalAccuracy: l.verticalAccuracy, speedAccuracy: speedAccuracy, courseAccuracy: l.courseAccuracy)
    }
}

extension CLAuthorizationStatus {
    var name: String {
        switch self {
        case .authorizedAlways: "always"
        case .authorizedWhenInUse: "while using"
        case .denied: "denied"
        case .restricted: "restricted"
        default: "not asked"
        }
    }
}
