import CoreLocation
import Observation
import SwiftData
import TripCore
import UIKit

/// One line in the list of trips. Only an index: everything in it can be worked out again from the trip's folder.
@Model
final class Trip {
    @Attribute(.unique) var id: UUID
    var start: Date
    var end: Date
    var source: String
    /// Metres.
    var distance: Double
    var movingTime: Double
    /// m/s
    var topSpeed: Double
    /// Seconds in which the app was not running, which should be none.
    var lostTime: Double
    var gapCount: Int
    var name: String?
    var startPlace: String?
    var endPlace: String?
    /// Somebody else drove. Shown, but not counted.
    var passenger: Bool = false

    init(_ info: TripInfo) {
        let s = info.summary ?? TripSummary()
        id = info.id
        start = info.start
        end = info.end ?? info.start
        source = info.source.rawValue
        distance = s.distance
        movingTime = s.movingTime
        topSpeed = s.topSpeed
        lostTime = s.gaps.filter { $0.cause == .notRunning }.reduce(0) { $0 + $1.duration }
        gapCount = s.gaps.count
        name = info.name
        startPlace = info.startPlace
        endPlace = info.endPlace
        passenger = info.passenger ?? false
    }

    var wasDetected: Bool { source == TripSource.automatic.rawValue }

    var duration: TimeInterval { end.timeIntervalSince(start) }

    var title: String {
        if let name, !name.isEmpty { return name }
        if let startPlace, let endPlace { return startPlace == endPlace ? "Around \(startPlace)" : "\(startPlace) to \(endPlace)" }
        switch Calendar.current.component(.hour, from: start) {
        case 4..<12: return "Morning Drive"
        case 12..<17: return "Afternoon Drive"
        case 17..<21: return "Evening Drive"
        default: return "Night Drive"
        }
    }
}

@MainActor @Observable
final class TripLibrary {
    @ObservationIgnored let container: ModelContainer
    @ObservationIgnored let store: TripStore
    @ObservationIgnored private let log: LineLog
    @ObservationIgnored private var lookingUp = false
    private var context: ModelContext { container.mainContext }

    init(store: TripStore, log: LineLog, file: URL) {
        self.store = store
        self.log = log
        container = Self.open(file, log)
    }

    /// The index may be thrown away and built again, so a damaged one is no reason to fail.
    private static func open(_ file: URL, _ log: LineLog) -> ModelContainer {
        if let container = try? ModelContainer(for: Trip.self, configurations: ModelConfiguration(url: file)) { return container }
        if UIApplication.shared.isProtectedDataAvailable {
            log.add("INDEX could not be opened and is built again")
            for end in ["", "-shm", "-wal"] { try? FileManager.default.removeItem(at: URL(filePath: file.path(percentEncoded: false) + end)) }
            if let container = try? ModelContainer(for: Trip.self, configurations: ModelConfiguration(url: file)) { return container }
        }
        log.add("INDEX is kept in memory for now")
        // Without a file there is nothing left that could fail except the model itself.
        return try! ModelContainer(for: Trip.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    /// Makes the index say what the folders say.
    func sync() {
        let trips = store.all().filter { $0.end != nil }
        let known = Dictionary(uniqueKeysWithValues: ((try? context.fetch(FetchDescriptor<Trip>())) ?? []).map { ($0.id, $0) })
        let there = Set(trips.map(\.id))
        for info in trips where known[info.id] == nil { context.insert(Trip(info)) }
        for (id, trip) in known where !there.contains(id) { context.delete(trip) }
        save()
    }

    func add(_ info: TripInfo) {
        context.insert(Trip(info))     // the unique id makes this an update if the trip is already there
        save()
        Task { await findPlaces() }
    }

    func rename(_ trip: Trip, to name: String) {
        guard var info = store.trip(trip.id) else { return }
        info.name = name.isEmpty ? nil : name
        guard (try? store.save(info)) != nil else { return }
        trip.name = info.name
        save()
    }

    func setPassenger(_ trip: Trip, _ passenger: Bool) {
        guard var info = store.trip(trip.id) else { return }
        info.passenger = passenger ? true : nil
        guard (try? store.save(info)) != nil else { return }
        trip.passenger = passenger
        save()
    }

    func delete(_ trip: Trip) {
        do {
            try store.delete(trip.id)
            log.add("DELETED \(trip.id)")
            context.delete(trip)
            save()
        } catch { log.add("ERROR deleting: \(error)") }
    }

    func deleteAll() {
        ((try? context.fetch(FetchDescriptor<Trip>())) ?? []).forEach(delete)
        log.clear()
    }

    private func save() { do { try context.save() } catch { log.add("ERROR saving the index: \(error)") } }

    /// Asks Apple for the names of the places where trips start and end. A few at a time, because Apple limits how often an app may ask.
    func findPlaces() async {
        guard !lookingUp, UIApplication.shared.applicationState == .active else { return }
        lookingUp = true
        defer { lookingUp = false }
        var request = FetchDescriptor<Trip>(predicate: #Predicate { $0.startPlace == nil }, sortBy: [SortDescriptor(\.start, order: .reverse)])
        request.fetchLimit = 5
        for trip in (try? context.fetch(request)) ?? [] {
            guard var info = store.trip(trip.id), let a = info.summary?.start, let b = info.summary?.end,
                  let from = await Self.name(of: a), let to = await Self.name(of: b) else { continue }
            info.startPlace = from
            info.endPlace = to
            guard (try? store.save(info)) != nil else { continue }
            trip.startPlace = from
            trip.endPlace = to
            save()
        }
    }

    private static func name(of p: GeoPoint) async -> String? {
        let place = try? await CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: p.latitude, longitude: p.longitude)).first
        return place?.subLocality ?? place?.locality ?? place?.name
    }
}
