import XCTest
#if canImport(FoundationXML)
import FoundationXML
#endif
@testable import TripCore

final class ExportTests: XCTestCase {
    /// Counts elements and remembers the text of names, as another app would read the file.
    private final class Reader: NSObject, XMLParserDelegate {
        var counts: [String: Int] = [:], name = "", inName = false
        func parser(_ parser: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) { counts[e, default: 0] += 1; inName = e == "name" }
        func parser(_ parser: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) { inName = false }
        func parser(_ parser: XMLParser, foundCharacters s: String) { if inName { name += s } }
    }

    func testGPXIsValidAndBreaksTheTrackAtGaps() throws {
        let fixes = drive(seconds: 100, speed: 15) + drive(from: 160, seconds: 100, speed: 15, metresAlready: 2400)
        let text = Export.gpx(name: "Home & <Work>", fixes: fixes, gaps: [Gap(start: at(100), end: at(160), cause: .noSignal)])
        let reader = Reader(), parser = XMLParser(data: Data(text.utf8))
        parser.delegate = reader
        XCTAssertTrue(parser.parse())
        XCTAssertEqual(reader.name, "Home & <Work>")
        XCTAssertEqual(reader.counts["trkseg"], 2)
        XCTAssertEqual(reader.counts["trkpt"], 202)
        XCTAssertEqual(reader.counts["time"], 202)
    }

    func testCSVHasEveryValueOfEveryFix() {
        var bad = fix(1, speed: -1); bad.time = at(1.25)
        let lines = Export.csv([fix(0, speed: 12.5), bad]).split(separator: "\n")
        XCTAssertEqual(lines.count, 3)
        XCTAssertEqual(lines.first, "time,latitude,longitude,altitude_m,speed_mps,course_deg,horizontal_accuracy_m,vertical_accuracy_m,speed_accuracy_mps,course_accuracy_deg")
        XCTAssertEqual(lines.dropFirst().first, "2026-09-21T14:13:20.000Z,12.9763,77.5929,900.0,12.5,90.0,5.0,4.0,0.5,3.0")
        XCTAssertEqual(lines.last?.prefix(24), "2026-09-21T14:13:21.250Z")
    }

    func testMotionCSV() {
        let lines = Export.csv([motion(0)]).split(separator: "\n")
        XCTAssertEqual(lines.first, "time,acceleration_x_g,acceleration_y_g,acceleration_z_g,gravity_x_g,gravity_y_g,gravity_z_g,rotation_x_radps,rotation_y_radps,rotation_z_radps")
        XCTAssertEqual(lines.last, "2026-09-21T14:13:20.000Z,0.01,-0.02,0.03,0.0,-0.6,-0.8,0.1,0.0,-0.1")
    }

    func testEverythingAsJSON() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString), store = TripStore(folder: root)
        defer { try? FileManager.default.removeItem(at: root) }
        for start in [0.0, 1000] {
            let info = try store.begin(.manual, at: at(start))
            try store.append(drive(from: start, seconds: 300, speed: 15), [], to: info.id)
            _ = try store.finish(info, at: at(start + 300), .stopped)
        }
        let file = root.appendingPathComponent("all.json")
        try Export.everything(in: store, to: file, now: at(5000))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        let trips = try XCTUnwrap(json["trips"] as? [[String: Any]])
        XCTAssertEqual(json["exported"] as? String, "2026-09-21T15:36:40.000Z")
        XCTAssertEqual(trips.count, 2)
        XCTAssertEqual((trips.first?["trip"] as? [String: Any])?["start"] as? String, "2026-09-21T14:30:00.000Z")
        XCTAssertEqual((trips.first?["fixes"] as? [Any])?.count, 301)
    }

    func testJSONWithoutTripsIsStillJSON() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("all.json")
        try Export.everything(in: TripStore(folder: root.appendingPathComponent("none")), to: file, now: at(0))
        XCTAssertEqual((try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])?["trips"] as? [String], [])
    }
}

final class LineLogTests: XCTestCase {
    private let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".log")
    override func tearDown() { try? FileManager.default.removeItem(at: url) }

    func testLinesSurviveARestart() {
        LineLog(url: url).add("START shortcut", at: at(0))
        let log = LineLog(url: url)
        log.add("END shortcut", at: at(1))
        XCTAssertEqual(log.text, "2026-09-21T14:13:20.000Z START shortcut\n2026-09-21T14:13:21.000Z END shortcut\n")
    }

    func testALongLogKeepsTheNewestLines() {
        let log = LineLog(url: url, limit: 5000)
        for i in 0..<500 { log.add("line \(i)", at: at(Double(i))) }
        XCTAssertLessThanOrEqual(log.text.utf8.count, 5000)
        XCTAssertTrue(log.text.hasSuffix("line 499\n"))
        XCTAssertTrue(log.text.hasPrefix("2026-"), "cut at the start of a line")
    }

    func testClear() {
        let log = LineLog(url: url)
        log.add("x")
        log.clear()
        XCTAssertEqual(log.text, "")
        log.add("y", at: at(0))
        XCTAssertEqual(log.text, "2026-09-21T14:13:20.000Z y\n")
    }
}
