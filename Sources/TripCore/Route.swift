import Foundation

/// A stretch without usable positions. Never filled with made-up speed.
public struct Gap: Codable, Equatable, Sendable {
    public enum Cause: String, Codable, Sendable {
        /// The app was running, but there was no good position: a tunnel, a basement, under a flyover.
        case noSignal
        /// The motion sensors were silent too, so iOS had stopped the app. This should not happen and is worth looking into.
        case notRunning
        /// There is no motion data to tell the two apart.
        case unknown
    }
    public var start: Date, end: Date, cause: Cause
    public init(start: Date, end: Date, cause: Cause) { self.start = start; self.end = end; self.cause = cause }
    public var duration: TimeInterval { end.timeIntervalSince(start) }
}

public struct TripSummary: Codable, Equatable, Sendable {
    /// Metres, including the straight lines across gaps.
    public var distance = 0.0
    /// The part of `distance` that is only a straight line across a gap.
    public var gapDistance = 0.0
    /// Seconds spent moving, without gaps.
    public var movingTime = 0.0
    /// m/s
    public var topSpeed = 0.0
    public var gaps: [Gap] = []
    public var fixes = 0, rejected = 0
    public var start: GeoPoint?, end: GeoPoint?

    public init() {}
    /// m/s while moving. The distance across gaps has no time to go with it, so it stays out.
    public var movingSpeed: Double { movingTime > 0 ? (distance - gapDistance) / movingTime : 0 }
}

/// Turns raw fixes into the way the car went: drops what cannot be true and adds up the rest. Also runs live, one fix at a time.
public struct Route: Sendable {
    /// Seconds without a usable fix that count as a gap.
    static let gapLength: TimeInterval = 10
    /// Upper ends of the speed bands on the map, km/h.
    public static let bands = [10.0, 30, 50, 80]

    private enum Link { case follows, gap, jump }

    public private(set) var fixes: [LocationSample] = []
    public private(set) var distance = 0.0
    private var links: [Link] = []
    private var gapDistance = 0.0, movingTime = 0.0, rejected = 0
    /// Distance is measured from here. It moves only when the car really has, so a parked car collects none.
    private var anchor: GeoPoint?
    /// Fixes the car could not have reached. Believed once several agree with each other.
    private var doubted: [LocationSample] = []

    public init() {}
    public init(_ samples: [LocationSample]) { samples.forEach { add($0) } }

    public mutating func add(_ s: LocationSample) {
        guard s.isUsable else { rejected += 1; return }
        guard let last = fixes.last else { return accept(s, .follows) }
        guard s.time > last.time else { return }
        if Self.canReach(s, from: last) {
            rejected += doubted.count
            doubted = []
            accept(s, s.time.timeIntervalSince(last.time) >= Self.gapLength ? .gap : .follows)
            return
        }
        if let previous = doubted.last, !Self.canReach(s, from: previous) { rejected += doubted.count; doubted = [] }
        doubted.append(s)
        guard doubted.count >= 4 else { return }
        let believed = doubted
        doubted = []
        accept(believed[0], .jump)
        believed.dropFirst().forEach { accept($0, .follows) }
    }

    private static func canReach(_ b: LocationSample, from a: LocationSample) -> Bool {
        let least = a.point.distance(to: b.point) - a.horizontalAccuracy - b.horizontalAccuracy
        return least / b.time.timeIntervalSince(a.time) <= max(a.speed, b.speed) * 1.5 + 15
    }

    private mutating func accept(_ s: LocationSample, _ link: Link) {
        defer { fixes.append(s); links.append(link) }
        guard let last = fixes.last, let from = anchor, link != .jump else { anchor = s.point; return }
        let moved = from.distance(to: s.point)
        if s.speed > 1.5 || moved > max(15, s.horizontalAccuracy) {
            distance += moved
            if link == .gap { gapDistance += moved }
            anchor = s.point
        }
        if link == .follows, s.speed > 1 { movingTime += s.time.timeIntervalSince(last.time) }
    }

    /// `motion`: the times of the motion readings, which show whether the app was running.
    public func summary(from start: Date, to end: Date, motion: [Date]) -> TripSummary {
        var s = TripSummary()
        s.distance = distance; s.gapDistance = gapDistance; s.movingTime = movingTime
        s.fixes = fixes.count; s.rejected = rejected + doubted.count
        s.start = fixes.first?.point; s.end = fixes.last?.point
        s.topSpeed = steadySpeeds.max() ?? 0
        let times = [start] + fixes.map(\.time) + [end]
        s.gaps = zip(times, times.dropFirst()).filter { $1.timeIntervalSince($0) >= Self.gapLength }
            .map { Gap(start: $0, end: $1, cause: Self.cause(from: $0, to: $1, motion: motion)) }
        return s
    }

    private static func cause(from start: Date, to end: Date, motion: [Date]) -> Gap.Cause {
        guard !motion.isEmpty else { return .unknown }
        var low = 0, high = motion.count
        while low < high { let m = (low + high) / 2; if motion[m] < start { low = m + 1 } else { high = m } }
        let inside = [start] + motion[low...].prefix { $0 <= end } + [end]
        let silent = zip(inside, inside.dropFirst()).map { $1.timeIntervalSince($0) }.filter { $0 > 1 }.reduce(0, +)
        return silent > end.timeIntervalSince(start) / 2 ? .notRunning : .noSignal
    }

    /// The speed at each fix as the middle one of up to five neighbours, so that one or two wild values disappear.
    private var steadySpeeds: [Double] {
        fixes.indices.map { i in
            var from = i, to = i
            while from > max(0, i - 2), links[from] == .follows { from -= 1 }
            while to < min(fixes.count - 1, i + 2), links[to + 1] == .follows { to += 1 }
            let near = fixes[from...to].map(\.speed).sorted()
            return near[(near.count - 1) / 2]
        }
    }
}

extension Route {
    /// A part of the line on the map: a number for its speed band, or a gap.
    public struct Piece: Equatable, Sendable {
        public enum Kind: Equatable, Sendable { case speed(Int), gap }
        public var kind: Kind, points: [GeoPoint]
    }

    public var pieces: [Piece] {
        var out: [Piece] = [], band: Int?
        for (i, speed) in steadySpeeds.enumerated() {
            let point = fixes[i].point, kmh = speed * 3.6
            guard i > 0 else { continue }
            if links[i] != .follows {
                out.append(Piece(kind: .gap, points: [fixes[i - 1].point, point]))
                band = nil
                continue
            }
            // The band changes only when the speed is clearly outside it, or the line would flicker between two colours.
            if let b = band, kmh >= (b > 0 ? Self.bands[b - 1] - 2 : 0), kmh <= (b < Self.bands.count ? Self.bands[b] + 2 : .infinity) {
                // A standing car would add hundreds of points on one spot.
                if out[out.count - 1].points.last!.distance(to: point) >= 5 || i == fixes.count - 1 { out[out.count - 1].points.append(point) }
            } else {
                let now = Self.bands.firstIndex { kmh < $0 } ?? Self.bands.count
                band = now
                out.append(Piece(kind: .speed(now), points: [out.last?.points.last ?? fixes[i - 1].point, point]))
            }
        }
        return out
    }
}
