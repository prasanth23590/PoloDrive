import SwiftUI
import TripCore

/// What the sensors say right now, and what happened while nobody was looking.
struct DebugView: View {
    @Environment(TripRecorder.self) private var recorder
    @State private var log = ""
    @State private var shared: SharedFile?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { time in
            List {
                Section("Trip") {
                    line("State", phase)
                    line("Positions used", "\(recorder.route.fixes.count)")
                    line("Distance", TripText.distance(recorder.route.distance))
                }
                Section("GPS") {
                    if let f = recorder.lastFix {
                        line("Age", String(format: "%.1f s", time.date.timeIntervalSince(f.time)))
                        line("Position", String(format: "%.5f, %.5f \u{00B1} %.0f m", f.latitude, f.longitude, f.horizontalAccuracy))
                        line("Speed", String(format: "%.1f km/h \u{00B1} %.1f", f.speed * 3.6, f.speedAccuracy * 3.6))
                        line("Course", String(format: "%.0f\u{00B0} \u{00B1} %.0f", f.course, f.courseAccuracy))
                        line("Altitude", String(format: "%.0f m \u{00B1} %.0f", f.altitude, f.verticalAccuracy))
                        line("Good enough", f.isUsable ? "Yes" : "No")
                    } else { Text("Runs only during a trip").foregroundStyle(.secondary) }
                }
                Section("Motion") {
                    if let m = recorder.lastMotion {
                        line("Acceleration", vector(m.acceleration, "g"))
                        line("Gravity", vector(m.gravity, "g"))
                        line("Rotation", vector(m.rotation, "rad/s"))
                    } else { Text("Runs only during a trip").foregroundStyle(.secondary) }
                }
                Section("Log, newest first") {
                    Text(log.isEmpty ? "Empty" : log).font(.system(.caption2, design: .monospaced)).textSelection(.enabled)
                }
            }
            .themedList()
        }
        .navigationTitle("Debug").navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Share Log", systemImage: "square.and.arrow.up", action: share) }
        .sheet(item: $shared) { ShareSheet(file: $0.url) }
        .task {
            while !Task.isCancelled {
                log = Services.shared.log.text.split(separator: "\n").suffix(150).reversed().joined(separator: "\n")
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private var phase: String {
        switch recorder.phase {
        case .idle: "Waiting"
        case .recording: "Recording"
        case .ending(let since): "Ending since \(since.formatted(date: .omitted, time: .standard))"
        }
    }

    private func line(_ title: String, _ value: String) -> some View { LabeledContent(title) { Text(value).monospacedDigit() } }
    private func vector(_ v: Vector3, _ unit: String) -> String { String(format: "%+.2f  %+.2f  %+.2f %@", v.x, v.y, v.z, unit) }

    private func share() {
        let url = URL.temporaryDirectory.appending(path: "PoloDrive log.txt")
        guard (try? Services.shared.log.text.write(to: url, atomically: true, encoding: .utf8)) != nil else { return }
        shared = SharedFile(url: url)
    }
}
