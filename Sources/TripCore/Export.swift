import Foundation

extension Date {
    /// UTC with milliseconds: 2026-09-21T14:13:20.000Z
    var stamp: String { formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)) }
}

public enum Export {
    /// GPX 1.1. A gap ends one track segment and starts another, so that no program draws a line through it.
    public static func gpx(name: String, fixes: [LocationSample], gaps: [Gap]) -> String {
        let title = [("&", "&amp;"), ("<", "&lt;"), (">", "&gt;")].reduce(name) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
        var out = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="PoloDrive" xmlns="http://www.topografix.com/GPX/1/1">
        <trk><name>\(title)</name><trkseg>

        """
        var last: Date?
        for f in fixes {
            if let last, gaps.contains(where: { $0.start >= last && $0.end <= f.time }) { out += "</trkseg><trkseg>\n" }
            last = f.time
            let speed = f.speed >= 0 ? "<extensions><speed>\(f.speed)</speed></extensions>" : ""
            out += "<trkpt lat=\"\(f.latitude)\" lon=\"\(f.longitude)\"><ele>\(f.altitude)</ele><time>\(f.time.stamp)</time>\(speed)</trkpt>\n"
        }
        return out + "</trkseg></trk></gpx>\n"
    }

    /// Every fix as it was recorded, the poor ones included.
    public static func csv(_ fixes: [LocationSample]) -> String {
        table("time,latitude,longitude,altitude_m,speed_mps,course_deg,horizontal_accuracy_m,vertical_accuracy_m,speed_accuracy_mps,course_accuracy_deg", fixes) {
            ($0.time, [$0.latitude, $0.longitude, $0.altitude, $0.speed, $0.course, $0.horizontalAccuracy, $0.verticalAccuracy, $0.speedAccuracy, $0.courseAccuracy])
        }
    }

    public static func csv(_ motion: [MotionSample]) -> String {
        table("time,acceleration_x_g,acceleration_y_g,acceleration_z_g,gravity_x_g,gravity_y_g,gravity_z_g,rotation_x_radps,rotation_y_radps,rotation_z_radps", motion) { m in
            (m.time, [m.acceleration, m.gravity, m.rotation].flatMap { [$0.x, $0.y, $0.z] })
        }
    }

    private static func table<S>(_ head: String, _ rows: [S], _ cells: (S) -> (Date, [Double])) -> String {
        rows.reduce(into: head + "\n") { out, row in
            let (time, values) = cells(row)
            out += time.stamp + "," + values.map { "\($0)" }.joined(separator: ",") + "\n"
        }
    }

    /// All trips with all their fixes, written trip by trip so that years of driving do not have to fit into memory. Raw motion is left out: it is
    /// many times larger and can be shared per trip.
    public static func everything(in store: TripStore, to url: URL, now: Date) throws {
        struct Entry: Encodable { var trip: TripInfo, fixes: [LocationSample] }
        let json = JSONEncoder()
        json.outputFormatting = .sortedKeys
        json.dateEncodingStrategy = .custom { date, encoder in
            var box = encoder.singleValueContainer()
            try box.encode(date.stamp)
        }
        try Data("{\"app\":\"PoloDrive\",\"version\":1,\"exported\":\"\(now.stamp)\",\"trips\":[".utf8).write(to: url)
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.seekToEnd()
        for (i, trip) in store.all().enumerated() {
            if i > 0 { try handle.write(contentsOf: Data(",".utf8)) }
            try handle.write(contentsOf: json.encode(Entry(trip: trip, fixes: store.fixes(trip))))
        }
        try handle.write(contentsOf: Data("]}\n".utf8))
    }
}
