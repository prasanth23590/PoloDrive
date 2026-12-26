import Foundation
import TripCore

/// Numbers as the driver reads them: km, km/h, hours and minutes.
enum TripText {
    static func distance(_ metres: Double) -> String {
        let km = metres / 1000
        return "\(km.formatted(.number.precision(.fractionLength(km < 100 ? 1 : 0)))) km"
    }
    static func speed(_ metresPerSecond: Double) -> String { "\(Int((metresPerSecond * 3.6).rounded())) km/h" }
    static func duration(_ seconds: TimeInterval) -> String {
        let s = Int(seconds.rounded())
        return s < 60 ? "\(s) s" : s < 3600 ? "\(s / 60) min" : "\(s / 3600) h \(s % 3600 / 60) min"
    }
    /// For a stretch of a few seconds up to some minutes.
    static func short(_ seconds: TimeInterval) -> String {
        let s = Int(seconds.rounded())
        return s < 60 ? "\(s) s" : "\(s / 60) min \(s % 60) s"
    }
}

extension Gap.Cause {
    var title: String {
        switch self {
        case .noSignal: "No GPS signal"
        case .notRunning: "App was not running"
        case .unknown: "No position"
        }
    }
    var symbol: String { self == .notRunning ? "exclamationmark.triangle" : "antenna.radiowaves.left.and.right.slash" }
}
