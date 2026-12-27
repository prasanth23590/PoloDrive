import AVFAudio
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
    /// Lets iOS wake or launch the app when the phone has moved: to go on with a trip that was cut off, and to notice a drive that nothing announced.
    /// Its rough positions are not used.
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
    /// Not nil while GPS runs for a moment to see whether this is a drive.
    @ObservationIgnored private var watch: DriveWatch?
    @ObservationIgnored private var watchClock: Task<Void, Never>?
    @ObservationIgnored private var lastWatch = Date.distantPast
    @ObservationIgnored private let activities = CMMotionActivityManager()
    @ObservationIgnored private var carConnected = false
    private(set) var motionAllowed = CMMotionActivityManager.authorizationStatus()
    /// iOS reports the kind of access a moment after launch.
    @ObservationIgnored private var accessKnown = false

    init(store: TripStore, log: LineLog, library: TripLibrary) {
        self.store = store
        self.log = log
        self.library = library
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.activityType = .automotiveNavigation
        manager.pausesLocationUpdatesAutomatically = false
        guardian.delegate = self
        access = manager.authorizationStatus
        precise = manager.accuracyAuthorization == .fullAccuracy
        UIDevice.current.isBatteryMonitoringEnabled = true
        carConnected = Self.carPlayInUse
        // Only looks at where sound goes. The app has no audio session of its own, so music and directions are left alone.
        NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.audioRouteChanged() }
        }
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
        endWatch()
        handle(.start(source))
        return current != nil
    }

    func end(_ source: TripSource) {
        log.add("SIGNAL end, \(source.rawValue), \(phaseName)")
        if source == .manual { UserDefaults.standard.set(Date.now, forKey: Self.stoppedKey) }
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

    private func handle(_ signal: TripState.Signal, at time: Date = .now) {
        for effect in state.handle(signal, at: time) {
            switch effect {
            case .begin(let source, let time): begin(source, at: time)
            case .finish(let time, let reason): finish(at: time, reason)
            }
        }
        // Remembered on disk, so that a trip that is cut off now still ends at the right moment.
        var since: Date?
        if case .ending(let date) = state.phase, !state.isGuessing { since = date }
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
        watchParkingPlace()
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
        lastPowerLine = .distantPast
        saveEnergy()
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        // iOS accepts a new session only from the foreground. With "Always" access it is not needed.
        if UIApplication.shared.applicationState != .background { background = CLBackgroundActivitySession() }
        manager.startUpdatingLocation()
        if sensors.isDeviceMotionAvailable {
            sensors.deviceMotionUpdateInterval = motionInterval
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
                self.saveEnergy()
                self.audioRouteChanged()     // iOS does not always tell a background app
                self.handle(.tick)
            }
        }
    }

    @ObservationIgnored private var lastPowerLine = Date.distantPast
    @ObservationIgnored private var lastWork = 0.0
    private var isHot: Bool { [.serious, .critical].contains(ProcessInfo.processInfo.thermalState) }
    /// Slower in a hot phone, but still often enough to show that the app is running.
    private var motionInterval: TimeInterval { isHot ? 1.0 / 5 : 1.0 / 25 }

    /// Apple: the navigation accuracy is for a phone that is plugged in, because it needs more power. A hot phone gets the plain one too.
    private func saveEnergy() {
        let plugged = [.charging, .full].contains(UIDevice.current.batteryState)
        let accuracy = plugged && !isHot ? kCLLocationAccuracyBestForNavigation : kCLLocationAccuracyBest
        if manager.desiredAccuracy != accuracy { manager.desiredAccuracy = accuracy }
        if sensors.isDeviceMotionActive, sensors.deviceMotionUpdateInterval != motionInterval { sensors.deviceMotionUpdateInterval = motionInterval }
        guard Date.now.timeIntervalSince(lastPowerLine) >= 300 else { return }
        // How much of the processor this app itself has used, to tell its share from that of maps and CarPlay.
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        let work = Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1_000_000
        let share = lastPowerLine == .distantPast ? "" : String(format: ", this app %.1f %% of one core", (work - lastWork) / Date.now.timeIntervalSince(lastPowerLine) * 100)
        let heat = switch ProcessInfo.processInfo.thermalState { case .nominal: "normal"; case .fair: "warm"; case .serious: "hot"; case .critical: "very hot"; @unknown default: "?" }
        let screen = UIApplication.shared.applicationState == .active ? "app on screen" : "app in background"
        log.add("POWER battery \(battery), phone \(heat), \(screen), GPS \(accuracy == kCLLocationAccuracyBest ? "normal" : "navigation")\(share)")
        lastPowerLine = .now
        lastWork = work
    }

    private func stopSensors() {
        clock?.cancel()
        clock = nil
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
        sensors.stopDeviceMotionUpdates()
        background?.invalidate()
        background = nil
        lastFix = nil
        lastMotion = nil
    }

    private func add(_ location: CLLocation) {
        let fix = LocationSample(location)
        if watch != nil { watch?.add(fix); return judgeWatch() }
        guard current != nil else { return }
        if lastFix == nil { log.add("GPS first: \(location.describe)") }
        record(fix)
    }

    private func record(_ fix: LocationSample) {
        guard current != nil else { return }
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

    // MARK: drives that nothing announced

    static let detectKey = "detect.drives", stoppedKey = "stopped.by.hand"
    private var detects: Bool { UserDefaults.standard.object(forKey: Self.detectKey) as? Bool ?? true }
    private static var carPlayInUse: Bool { AVAudioSession.sharedInstance().currentRoute.outputs.contains { $0.portType == .carAudio } }
    private var stoppedByHand: Date? { UserDefaults.standard.object(forKey: Self.stoppedKey) as? Date }

    /// Asks iOS to wake the app when the phone moves. Costs next to nothing, because it uses the mobile network and not GPS.
    func updateGuardian() {
        if access == .authorizedAlways, detects || current != nil { guardian.startMonitoringSignificantLocationChanges() }
        else { guardian.stopMonitoringSignificantLocationChanges() }
    }

    /// Leaving the place where the car was left is the earliest sign of the next drive.
    private func watchParkingPlace() {
        guard access == .authorizedAlways, detects, let last = route.fixes.last else { return }
        let region = CLCircularRegion(center: CLLocationCoordinate2D(last.point), radius: 150, identifier: "parked")
        region.notifyOnEntry = false
        guardian.startMonitoring(for: region)
    }

    /// CarPlay connecting shows in where sound goes, if the app happens to be running. Its end counts only if the car then stays put.
    private func audioRouteChanged() {
        let now = Self.carPlayInUse
        guard now != carConnected else { return }
        carConnected = now
        log.add("AUDIO \(now ? "goes to" : "left") the car")
        // Stands in for the End Trip automation. If the car drives on, it was only a call or headphones.
        if !now, current != nil { return handle(.carLeft) }
        guard now, DriveWatch(since: .now, stoppedByHand: stoppedByHand).verdict(at: .now) != .notDriving else { return }
        start(.shortcut)
    }

    /// GPS runs for up to a minute and a half. A trip starts only if it sees the car drive.
    private func lookForDrive(_ why: String) {
        guard detects, current == nil, watch == nil, access == .authorizedAlways, Date.now.timeIntervalSince(lastWatch) > 120 else { return }
        var new = DriveWatch(since: .now, stoppedByHand: stoppedByHand)
        guard new.verdict(at: .now) == .waiting else { return }
        new.activity = nil
        watch = new
        lastWatch = .now
        log.add("LOOKING for a drive, \(why)")
        let task = UIApplication.shared.beginBackgroundTask(withName: "Look for a drive")
        manager.allowsBackgroundLocationUpdates = true
        manager.startUpdatingLocation()
        watchClock = Task { [weak self] in
            defer { UIApplication.shared.endBackgroundTask(task) }
            while !Task.isCancelled, self?.watch != nil {
                if let activity = await self?.recentActivity() { self?.watch?.activity = activity }
                self?.judgeWatch()
                try? await Task.sleep(for: .seconds(10))
            }
        }
    }

    private func judgeWatch() {
        guard let watch else { return }
        switch watch.verdict(at: .now) {
        case .waiting: break
        case .notDriving:
            log.add("NO drive, \(watch.fixes.count) positions")
            endWatch()
            manager.stopUpdatingLocation()
            manager.allowsBackgroundLocationUpdates = false
        case .driving(let since):
            carConnected = Self.carPlayInUse
            log.add("DRIVE found, CarPlay \(carConnected ? "connected" : "not connected")")
            endWatch()
            handle(.start(carConnected ? .shortcut : .automatic), at: since)
            // What the look has seen is the beginning of the trip.
            for fix in watch.fixes where fix.time >= since { record(fix) }
        }
    }

    private func endWatch() {
        watchClock?.cancel()
        watchClock = nil
        watch = nil
    }

    /// The latest thing the phone was sure of in the past five minutes.
    private func recentActivity() async -> DriveWatch.Activity? {
        guard CMMotionActivityManager.isActivityAvailable(), CMMotionActivityManager.authorizationStatus() == .authorized else { return nil }
        return await withCheckedContinuation { answer in
            activities.queryActivityStarting(from: .now.addingTimeInterval(-300), to: .now, to: .main) { list, _ in
                let sure = (list ?? []).last { $0.confidence != .low && ($0.automotive || $0.walking || $0.running || $0.cycling) }
                answer.resume(returning: sure.map { $0.automotive ? .automotive : $0.cycling ? .cycling : .walking })
            }
        }
    }

    /// iOS has no function that only asks. The first question about past activities brings up the prompt.
    func askForMotion() {
        activities.queryActivityStarting(from: .now.addingTimeInterval(-60), to: .now, to: .main) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.motionAllowed = CMMotionActivityManager.authorizationStatus() }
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
        MainActor.assumeIsolated {
            if manager === self.manager { locations.forEach(add) }
            // The first answer is often an old position from the memory of the iPhone.
            else if let last = locations.last, last.timestamp.timeIntervalSinceNow > -60 { lookForDrive("the phone moved") }
        }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didExitRegion region: CLRegion) {
        MainActor.assumeIsolated { lookForDrive("left the parking place") }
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
            updateGuardian()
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
