import XCTest
@testable import TripCore

final class RouteTests: XCTestCase {
    private func summary(_ samples: [LocationSample], motion: [MotionSample]? = nil, to end: Double? = nil) -> TripSummary {
        let last = end.map(at) ?? samples.last!.time
        return Route(samples).summary(from: t0, to: last, motion: (motion ?? motions(0, last.timeIntervalSince(t0))).map(\.time))
    }

    // MARK: distance and speed

    func testDistanceAgreesWithTheEllipsoid() {
        // 1000 m north, east and north-east by Vincenty's formula (tools/make_known_track.py).
        for (from, to) in [((12.9763, 77.5929), (12.985339113, 77.5929)), ((12.9763, 77.5929), (12.976299837, 77.602117011)),
                           ((12.9763, 77.5929), (12.982691537, 77.599417578)), ((28.6139, 77.2090), (28.622922869, 77.209)),
                           ((28.6139, 77.2090), (28.613899614, 77.219225075)), ((28.6139, 77.2090), (28.62027994, 77.216230657))] {
            XCTAssertEqual(GeoPoint(from.0, from.1).distance(to: GeoPoint(to.0, to.1)), 1000, accuracy: 0.2)
        }
    }

    func testDirectionBetweenTwoPlaces() {
        // The same points as above: 1000 m north, east and north-east by Vincenty's formula.
        let here = GeoPoint(12.9763, 77.5929), north = GeoPoint(12.985339113, 77.5929), east = GeoPoint(12.976299837, 77.602117011), between = GeoPoint(12.982691537, 77.599417578)
        XCTAssertEqual(here.direction(to: north), 0, accuracy: 0.05)
        XCTAssertEqual(here.direction(to: east), 90, accuracy: 0.05)
        XCTAssertEqual(here.direction(to: between), 45, accuracy: 0.05)
        XCTAssertEqual(north.direction(to: here), 180, accuracy: 0.05)
        XCTAssertEqual(east.direction(to: here), 270, accuracy: 0.05)
    }

    func testKnownTrack() throws {
        let track = try KnownTrack.load()
        let s = Route(track.fixes).summary(from: track.fixes[0].time, to: track.fixes.last!.time, motion: [])
        XCTAssertEqual(s.distance, track.metres, accuracy: track.metres * 0.01)
        XCTAssertEqual(s.topSpeed, track.top, accuracy: 0.1)
        XCTAssertEqual(s.gaps, [])
        // Standing: 20 s, 45 s and 20 s, and the seconds around them below walking pace.
        XCTAssertEqual(s.movingTime, track.seconds - 85, accuracy: 6)
    }

    func testOneWildSpeedIsNotTheTopSpeed() {
        var d = drive(seconds: 200, speed: 15)
        d[100].speed = 70; d[101].speed = 65
        XCTAssertEqual(summary(d).topSpeed, 15, accuracy: 0.01)
    }

    func testAJumpAndBackAddsNoDistance() {
        var d = drive(seconds: 200, speed: 15)
        for i in 100...101 { d[i].latitude += 0.005 }     // 550 m to the side, claimed to be accurate
        XCTAssertEqual(summary(d).distance, 3000, accuracy: 30)
    }

    func testAPositionThatStaysPutAfterAJumpIsBelieved() {
        // The phone was wrong before the jump. What follows is a normal drive somewhere else.
        let d = drive(seconds: 100, speed: 15) + drive(from: 101, seconds: 100, speed: 15, origin: GeoPoint(13.05, 77.60))
        let s = summary(d)
        XCTAssertEqual(s.distance - s.gapDistance, 3000, accuracy: 60)
        XCTAssertEqual(s.end?.latitude ?? 0, 13.05, accuracy: 0.001)
    }

    func testAParkedCarDoesNotCollectDistance() {
        let wander = (0...900).map { i in fix(Double(i), speed: 0.2, GeoPoint(12.9763 + 0.00004 * sin(Double(i) / 40), 77.5929 + 0.00004 * cos(Double(i) / 25))) }
        let s = summary(wander)
        XCTAssertEqual(s.fixes, 901)
        XCTAssertLessThan(s.distance, 1)
        XCTAssertEqual(s.movingTime, 0)
    }

    func testPoorFixesAreCountedButNotUsed() {
        var d = drive(seconds: 200, speed: 15)
        d[50].horizontalAccuracy = 300; d[50].latitude += 0.002
        d[60].speed = -1; d[70].horizontalAccuracy = -1
        let s = summary(d)
        XCTAssertEqual(s.rejected, 3)
        XCTAssertEqual(s.fixes, 198)
        XCTAssertEqual(s.distance, 3000, accuracy: 15)
    }

    // MARK: gaps

    func testATunnelIsAGapWithNoSignal() {
        let d = drive(seconds: 100, speed: 15) + drive(from: 160, seconds: 100, speed: 15, metresAlready: 2400)
        let s = summary(d)
        XCTAssertEqual(s.gaps, [Gap(start: at(100), end: at(160), cause: .noSignal)])
        XCTAssertEqual(s.gapDistance, 900, accuracy: 5)
        XCTAssertEqual(s.distance, 3900, accuracy: 20)
        XCTAssertEqual(s.movingTime, 200, accuracy: 2, "no speed is made up for the tunnel")
    }

    func testPoorFixesInABasementAreAGapToo() {
        var d = drive(seconds: 200, speed: 5)
        for i in 100...140 { d[i].horizontalAccuracy = 400 }
        XCTAssertEqual(summary(d).gaps, [Gap(start: at(99), end: at(141), cause: .noSignal)])
    }

    func testAHoleInMotionToMeansTheAppWasNotRunning() {
        let d = drive(seconds: 100, speed: 15) + drive(from: 160, seconds: 100, speed: 15, metresAlready: 2400)
        let s = summary(d, motion: motions(0, 101) + motions(158, 260))
        XCTAssertEqual(s.gaps, [Gap(start: at(100), end: at(160), cause: .notRunning)])
    }

    func testWithoutMotionDataTheCauseIsUnknown() {
        let d = drive(seconds: 100, speed: 15) + drive(from: 160, seconds: 100, speed: 15, metresAlready: 2400)
        XCTAssertEqual(summary(d, motion: []).gaps.map(\.cause), [.unknown])
    }

    func testWaitingForTheFirstAndAfterTheLastFixIsAGap() {
        let d = drive(from: 40, seconds: 100, speed: 15)
        let s = summary(d, to: 200)
        XCTAssertEqual(s.gaps, [Gap(start: at(0), end: at(40), cause: .noSignal), Gap(start: at(140), end: at(200), cause: .noSignal)])
    }

    func testATripWithoutAnyFixIsOneGap() {
        let s = Route([]).summary(from: t0, to: at(300), motion: motions(0, 300).map(\.time))
        XCTAssertEqual(s.gaps, [Gap(start: at(0), end: at(300), cause: .noSignal)])
        XCTAssertEqual(s.distance, 0)
    }

    // MARK: map

    func testMapPiecesFollowTheSpeed() {
        // 5 m/s is 18 km/h, 15 m/s is 54 km/h.
        let slow = drive(seconds: 50, speed: 5), fast = drive(from: 51, seconds: 50, speed: 15, metresAlready: 260)
        let pieces = Route(slow + fast).pieces
        XCTAssertEqual(pieces.map(\.kind), [.speed(1), .speed(3)])
        XCTAssertEqual(pieces.first?.points.last, pieces.last?.points.first, "the line has no holes where the colour changes")
    }

    func testMapShowsGapsApart() {
        let d = drive(seconds: 100, speed: 15) + drive(from: 160, seconds: 100, speed: 15, metresAlready: 2400)
        XCTAssertEqual(Route(d).pieces.map(\.kind), [.speed(3), .gap, .speed(3)])
    }

    func testBriefChangesOfSpeedDoNotCutTheLineToBits() {
        var d = drive(seconds: 300, speed: 13.8)          // around 50 km/h, back and forth over the border every second
        for i in d.indices { d[i].speed += i.isMultiple(of: 2) ? 0.5 : -0.5 }
        XCTAssert((1...3).contains(Route(d).pieces.count))
    }
}

/// Reads the fixture. The true values are in its description.
struct KnownTrack {
    var fixes: [LocationSample], metres: Double, seconds: Double, top: Double

    static func load() throws -> KnownTrack {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "known-track", withExtension: "gpx", subdirectory: "Fixtures"))
        let text = try String(contentsOf: url, encoding: .utf8)
        func number(_ name: String, in s: Substring) throws -> Double {
            let rest = try XCTUnwrap(s.range(of: name)).upperBound
            return try XCTUnwrap(Double(s[rest...].prefix { $0.isNumber || $0 == "." || $0 == "-" }))
        }
        let iso = ISO8601DateFormatter()
        let fixes = try text.split(separator: "\n").filter { $0.hasPrefix("<trkpt") }.map { line in
            let from = try XCTUnwrap(line.range(of: "<time>")).upperBound, to = try XCTUnwrap(line.range(of: "</time>")).lowerBound
            return LocationSample(time: try XCTUnwrap(iso.date(from: String(line[from..<to]))), latitude: try number("lat=\"", in: line), longitude: try number("lon=\"", in: line),
                                  altitude: 900, speed: try number("<speed>", in: line), course: 0, horizontalAccuracy: 5, verticalAccuracy: 4, speedAccuracy: 0.5, courseAccuracy: 3)
        }
        let whole = text[...]
        return KnownTrack(fixes: fixes, metres: try number("metres=", in: whole), seconds: try number("seconds=", in: whole), top: try number("top=", in: whole))
    }
}
