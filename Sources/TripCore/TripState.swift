import Foundation

/// Who started a trip.
public enum TripSource: String, Codable, Sendable { case manual, shortcut, automatic }
/// Why a trip ended.
public enum EndReason: String, Codable, Sendable { case stopped, disconnected, stationary }

/// Decides when a trip begins and ends. It has no clock and no sensors of its own: everything arrives as a signal with a time,
/// so it behaves the same in the car, after a crash and in a test.
public struct TripState: Equatable, Sendable {
    public enum Phase: Equatable, Sendable { case idle, recording, ending(since: Date) }
    public enum Signal: Equatable, Sendable { case start(TripSource), end(TripSource), carLeft, tick }
    public enum Effect: Equatable, Sendable { case begin(TripSource, at: Date), finish(at: Date, EndReason) }

    /// CarPlay may drop and come back within this time without splitting the trip.
    static let reconnect: TimeInterval = 180
    /// A trip without an end signal is over after standing this long.
    static let stationary: TimeInterval = 600
    /// m/s. Faster than walking away from the car, slower than the crawl of a traffic jam.
    static let driving = 2.0

    public private(set) var phase = Phase.idle
    /// When the car was last seen driving, or the start of the trip.
    private var lastMovement = Date.distantPast
    private var lastFix: LocationSample?
    /// The end is only a guess, because sound left the car. Calls and headphones do that too, so driving on takes it back.
    public private(set) var isGuessing = false

    public init() {}

    /// The state of a trip that was interrupted, worked out again from what was saved.
    public init(restoring start: Date, endingSince: Date?, locations: [LocationSample]) {
        phase = .recording
        lastMovement = start
        locations.forEach { add($0) }
        if let endingSince { phase = .ending(since: endingSince) }
    }

    public mutating func handle(_ signal: Signal, at now: Date) -> [Effect] {
        // The app may have been suspended, so what is overdue comes first.
        var effects = overdue(at: now)
        switch (signal, phase) {
        case (.start(let source), .idle):
            phase = .recording
            lastMovement = now
            lastFix = nil
            effects.append(.begin(source, at: now))
        case (.start, .ending):
            phase = .recording
            isGuessing = false
        case (.end(.manual), .recording):
            effects.append(finish(at: now, .stopped))
        case (.end(.manual), .ending(let since)):
            effects.append(finish(at: since, .disconnected))
        case (.end, .recording):
            phase = .ending(since: now)
        case (.carLeft, .recording):
            phase = .ending(since: now)
            isGuessing = true
        case (.end, .ending) where isGuessing:
            isGuessing = false
        case (.start, .recording), (.end, .idle), (.end, .ending), (.tick, _):
            break
        case (.carLeft, _): break
        }
        return effects
    }

    /// Every fix goes in here, so that standing still is noticed.
    public mutating func add(_ fix: LocationSample) {
        guard phase != .idle else { return }
        defer { lastFix = fix }
        // Two good fixes in a row, because a parked phone can report a single wild one.
        guard let lastFix, Self.isDriving(fix), Self.isDriving(lastFix), fix.time > lastMovement else { return }
        lastMovement = fix.time
        if isGuessing { phase = .recording; isGuessing = false }
    }

    private static func isDriving(_ fix: LocationSample) -> Bool { fix.isUsable && fix.speed >= driving }

    private mutating func overdue(at now: Date) -> [Effect] {
        switch phase {
        case .ending(let since) where now.timeIntervalSince(since) > Self.reconnect: [finish(at: since, .disconnected)]
        case .recording where now.timeIntervalSince(lastMovement) >= Self.stationary: [finish(at: lastMovement, .stationary)]
        default: []
        }
    }

    private mutating func finish(at time: Date, _ reason: EndReason) -> Effect {
        phase = .idle
        isGuessing = false
        lastFix = nil
        return .finish(at: time, reason)
    }
}
