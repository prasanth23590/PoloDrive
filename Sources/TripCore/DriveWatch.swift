import Foundation

/// Decides whether a drive has begun that nobody announced. iOS wakes the app when the phone has moved some distance; then GPS runs for a short while
/// and this looks at what it says. Only movement that GPS has seen counts, so a parked phone never starts a trip.
public struct DriveWatch: Sendable {
    /// What the phone's own motion detection says it is doing.
    public enum Activity: Equatable, Sendable { case automotive, walking, cycling }
    public enum Verdict: Equatable, Sendable { case waiting, notDriving, driving(since: Date) }

    /// How long to look before giving up, seconds.
    static let patience: TimeInterval = 90
    /// Whoever taps Stop does not want the trip to start again at the next corner.
    static let respectStop: TimeInterval = 1800
    /// m/s. Faster than anybody walks or runs for long.
    static let clearlyDriving = 5.0

    public var activity: Activity?
    public private(set) var fixes: [LocationSample] = []
    private let start: Date, stoppedByHand: Date?

    public init(since start: Date, stoppedByHand: Date?) { self.start = start; self.stoppedByHand = stoppedByHand }

    public mutating func add(_ fix: LocationSample) { fixes.append(fix) }

    public func verdict(at now: Date) -> Verdict {
        if let stoppedByHand, now.timeIntervalSince(stoppedByHand) < Self.respectStop { return .notDriving }
        // In slow traffic the speed alone does not say much, so the phone has to agree that it is in a car.
        let least = activity == .automotive ? TripState.driving : Self.clearlyDriving
        let run = Array(fixes.reversed().prefix { $0.isUsable && $0.speed >= least }.reversed())
        if activity != .cycling, run.count >= 3 { return .driving(since: run[0].time) }
        return now.timeIntervalSince(start) >= Self.patience ? .notDriving : .waiting
    }
}
