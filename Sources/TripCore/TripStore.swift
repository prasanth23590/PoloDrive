import Foundation

/// What is known about a trip besides its samples. A trip without an `end` is still being recorded, or was cut off by a crash.
public struct TripInfo: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var start: Date, source: TripSource
    /// The end signal has arrived, but CarPlay may still come back.
    public var endingSince: Date?
    public var end: Date?, reason: EndReason?, summary: TripSummary?
    public var name: String?, startPlace: String?, endPlace: String?
    /// `Car.id`. None for trips from before there was a choice.
    public var car: String?
    /// Somebody else drove. The trip stays, but does not count.
    public var passenger: Bool?

    public var duration: TimeInterval { (end ?? start).timeIntervalSince(start) }
}

/// One folder per trip: `trip.json`, `location.log` and `motion.log`. These files are the truth; the database in the app is only an index of them.
public struct TripStore: Sendable {
    public enum Outcome: Equatable, Sendable { case kept(TripInfo), tooShort(TripSummary) }

    /// Shorter trips are not kept: parking the car somewhere else, or plugging the phone in and out.
    static let leastDistance = 500.0, leastDuration: TimeInterval = 120

    public let folder: URL
    public init(folder: URL) { self.folder = folder }

    private func file(_ id: UUID, _ name: String) -> URL { folder.appendingPathComponent(id.uuidString).appendingPathComponent(name) }

    public func begin(_ source: TripSource, at start: Date, car: String? = nil) throws -> TripInfo {
        var info = TripInfo(id: UUID(), start: start, source: source)
        info.car = car
        try FileManager.default.createDirectory(at: folder.appendingPathComponent(info.id.uuidString), withIntermediateDirectories: true)
        try save(info)
        return info
    }

    public func save(_ info: TripInfo) throws {
        try JSONEncoder().encode(info).write(to: file(info.id, "trip.json"), options: .atomic)
    }

    public func append(_ fixes: [LocationSample], _ motion: [MotionSample], to id: UUID) throws {
        if !fixes.isEmpty { try append(SampleLog.encode(fixes), to: file(id, "location.log")) }
        if !motion.isEmpty { try append(SampleLog.encode(motion), to: file(id, "motion.log")) }
    }

    private func append(_ data: Data, to url: URL) throws {
        guard FileManager.default.fileExists(atPath: url.path) else { return try data.write(to: url) }
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: data)
    }

    /// Works out the summary and closes the trip, or removes it if it is too short. Throws, and removes nothing, if the samples cannot be read.
    public func finish(_ info: TripInfo, at end: Date, _ reason: EndReason) throws -> Outcome {
        var trip = info
        trip.end = end
        trip.reason = reason
        trip.endingSince = nil
        let recorded = try fixes(trip)
        let summary = Route(recorded).summary(from: trip.start, to: end, motion: try motion(trip).map(\.time))
        guard summary.distance >= Self.leastDistance || Self.wentSomewhere(recorded), trip.duration >= Self.leastDuration else {
            try delete(info.id)
            return .tooShort(summary)
        }
        trip.summary = summary
        try save(trip)
        return .kept(trip)
    }

    /// A distance of 0 can also mean that no fix was good enough to use. Such a trip is worth keeping, if only to find out why.
    private static func wentSomewhere(_ fixes: [LocationSample]) -> Bool {
        let known = fixes.filter { (0...200).contains($0.horizontalAccuracy) }
        guard let first = known.first else { return false }
        return known.contains { $0.point.distance(to: first.point) - $0.horizontalAccuracy - first.horizontalAccuracy >= leastDistance }
    }

    /// Newest first. A folder that cannot be read is left alone.
    public func all() -> [TripInfo] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.compactMap(UUID.init).compactMap(trip).sorted { $0.start > $1.start }
    }

    public func trip(_ id: UUID) -> TripInfo? {
        (try? Data(contentsOf: file(id, "trip.json"))).flatMap { try? JSONDecoder().decode(TripInfo.self, from: $0) }
    }

    /// The samples between start and end. A trip that was never closed has no end yet.
    public func fixes(_ info: TripInfo) throws -> [LocationSample] {
        SampleLog.locations(in: try read(file(info.id, "location.log"))).filter { $0.time >= info.start && $0.time <= info.end ?? .distantFuture }
    }

    public func motion(_ info: TripInfo) throws -> [MotionSample] {
        SampleLog.motion(in: try read(file(info.id, "motion.log"))).filter { $0.time >= info.start && $0.time <= info.end ?? .distantFuture }
    }

    /// No file means that nothing was recorded. A file that does not open is an error.
    private func read(_ url: URL) throws -> Data {
        FileManager.default.fileExists(atPath: url.path) ? try Data(contentsOf: url) : Data()
    }

    public func delete(_ id: UUID) throws { try FileManager.default.removeItem(at: folder.appendingPathComponent(id.uuidString)) }
}
