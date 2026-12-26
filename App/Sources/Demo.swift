#if DEBUG
import Foundation
import TripCore

/// For the simulator: `-demo` shows made-up trips in a folder of their own, `-tab trips` opens a tab, `-trip` opens the newest trip.
/// None of this is in a Release build.
enum Demo {
    private static let arguments = ProcessInfo.processInfo.arguments
    static let isOn = arguments.contains("-demo")
    static let opensTrip = arguments.contains("-trip")
    /// `-intent start` and `-intent end` run what the CarPlay automations run.
    static let intent = arguments.firstIndex(of: "-intent").flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
    static let folder = URL.temporaryDirectory.appending(path: "Demo")
    static var tab: RootView.Tab? { arguments.firstIndex(of: "-tab").flatMap { arguments.indices.contains($0 + 1) ? RootView.Tab(rawValue: arguments[$0 + 1]) : nil } }

    static func fill(_ store: TripStore) {
        guard isOn, store.all().isEmpty else { return }
        for (day, name) in [(0.4, "Office"), (1.4, "Home"), (6.2, "Sunday Drive")] {
            let start = Date.now.addingTimeInterval(-day * 86_400)
            guard var info = try? store.begin(.shortcut, at: start) else { continue }
            info.name = name
            var fixes: [LocationSample] = [], motion: [MotionSample] = [], x = 0.0, y = 0.0
            for i in 0..<1500 {
                let t = Double(i), speed = max(0, 9 + 9 * sin(t / 70) + 5 * sin(t / 23)), course = 60 + 50 * sin(t / 260)
                x += speed * sin(course * .pi / 180); y += speed * cos(course * .pi / 180)
                let time = start.addingTimeInterval(t)
                for half in [0, 0.5] { motion.append(MotionSample(time: time.addingTimeInterval(half), acceleration: Vector3(0, 0, 0), gravity: Vector3(0, 0, -1), rotation: Vector3(0, 0, 0))) }
                if (700..<745).contains(i), day < 1 { continue }     // a tunnel
                fixes.append(LocationSample(time: time, latitude: 12.95 + y / 110_600, longitude: 77.57 + x / 108_500, altitude: 900, speed: speed, course: course,
                                            horizontalAccuracy: 5, verticalAccuracy: 4, speedAccuracy: 0.4, courseAccuracy: 3))
            }
            try? store.append(fixes, motion, to: info.id)
            _ = try? store.finish(info, at: start.addingTimeInterval(1499), .disconnected)
        }
    }
}
#endif
